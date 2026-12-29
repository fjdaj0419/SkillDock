"use strict";

const $ = selector => document.querySelector(selector);
const esc = value => String(value ?? "").replace(/[&<>"']/g, c =>
    ({"&":"&amp;", "<":"&lt;", ">":"&gt;", '"':"&quot;", "'":"&#39;"})[c]);
const rpc = (op, params = {}) => {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.dock) {
        return window.webkit.messageHandlers.dock.postMessage({ op, ...params });
    }
    if (op === "copyText" && navigator.clipboard && params.path) {
        navigator.clipboard.writeText(String(params.path)).catch(() => {});
    }
    return fetch("/api/dock", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
            "X-SkillDock-Token": window.__SD_TOKEN__ || ""
        },
        body: JSON.stringify({ op, ...params })
    }).then(async res => {
        const payload = await res.json().catch(() => ({}));
        if (!res.ok || payload.error) {
            throw new Error(payload.error || ("请求失败 (" + res.status + ")"));
        }
        if ((op === "pickProject" || op === "pickSkill" || op === "pickAgentDir") && payload.result === "__PROMPT__") {
            const label = op === "pickProject" ? "请输入项目目录的完整路径" :
                (op === "pickAgentDir" ? "请输入该 Agent 的 Skills 目录路径" : "请输入包含 SKILL.md 的文件夹路径");
            const entered = window.prompt(label, "");
            if (!entered || !entered.trim()) return "";
            const trimmed = entered.trim();
            if (op === "pickProject") {
                await rpc("selectProject", { path: trimmed });
            } else if (op === "pickSkill") {
                await rpc("registerImportPath", { path: trimmed });
            }
            return trimmed;
        }
        return payload.result;
    });
};
const command = (action, value = "") => `data-do="${action}" data-value="${esc(value)}"`;
const button = (text, action, value = "", style = "", symbol = "") =>
    `<button class="btn ${style}" ${command(action, value)}>${symbol ? icon(symbol, 15) : ""}${esc(text)}</button>`;
const tool = (symbol, label, action, value = "", style = "") =>
    `<button class="tool ${style}" aria-label="${esc(label)}" title="${esc(label)}" ${command(action, value)}>${icon(symbol, 15)}</button>`;
const titles = {
    library: "技能库",
    matrix: "兼容矩阵",
    groups: "任务分组",
    budget: "预算与重叠",
    mcp: "MCP 同步",
    tests: "测试中心",
    team: "团队与仓库",
    audit: "审计与服务",
    health: "诊断与冲突",
    locks: "版本锁定",
    history: "操作记录",
    agents: "Agent 接入"
};
let langMode = "plain";
let themeMode = "light";
let teamCollapsed = false;
let prefsBootstrapped = false;
let batchMode = false;
const selectedSkills = new Set();
let externalChanged = false;
try { langMode = localStorage.getItem("skilldock.langMode") === "pro" ? "pro" : "plain"; } catch {}
try { themeMode = localStorage.getItem("skilldock.themeMode") === "dark" ? "dark" : "light"; } catch {}
document.documentElement.dataset.theme = themeMode;
const isPlain = () => langMode === "plain";
const L = (plain, pro) => (isPlain() ? plain : pro);
window.saveUIPref = patch => {
    try { rpc("savePrefs", patch).catch?.(() => {}); } catch {}
};

const actionsMap = {
    link: ["直接共用", "共享链接"],
    copy: ["单独复制", "独立安装"],
    sync: ["更新副本", "同步副本"],
    fix: ["自动修复", "辅助修复"],
    "fix-license": ["补齐许可", "写入许可证"],
    "fix-tmp": ["隔离临时路径", "修复临时路径并发"],
    "fix-port": ["隔离端口", "修复端口冲突"],
    "update-desc": ["更新简介", "更新触发描述"],
    relink: ["重连快捷方式", "修复软链接"],
    adapt: ["生成兼容版", "适配副本"],
    disable: ["停用入口", "停用入口"],
    unlink: ["取消快捷方式", "解除链接"],
    restore: ["撤回还原", "恢复变更"]
};
const actionLabel = key => actionsMap[key] ? L(actionsMap[key][0], actionsMap[key][1]) : key;
const stateLabels = {
    applied: ["已完成", "已完成"],
    partial: ["部分完成", "部分完成"],
    restored: ["已还原", "已恢复"],
    pending: ["待撤回", "待恢复"],
    restoring: ["待撤回", "待恢复"],
    failed: ["失败", "失败"]
};
const stateLabel = key => stateLabels[key] ? L(stateLabels[key][0], stateLabels[key][1]) : key;
const lockBadgeData = {
    locked: ["已锁定", "已锁定", "green"],
    drifted: ["有改动", "已漂移", "amber"],
    missing: ["已缺失", "已缺失", "red"],
    unlocked: ["未锁定", "未锁定", "muted"]
};
const severityMap = { high: ["高风险", "red"], medium: ["中风险", "amber"], low: ["提示", ""] };
const caseKindData = {
    trigger_positive: ["该启动时能启动", "正向触发"],
    trigger_negative: ["不该启动时不乱动", "反向排斥"],
    trigger_boundary: ["相似提问选对它", "边界竞争"],
    execution: ["实际运行检查", "执行验证"]
};
const caseKindLabel = key => caseKindData[key] ? L(caseKindData[key][0], caseKindData[key][1]) : key;
// Keep backend protocol values intact while showing plain-language labels to users.
const uiStatusMap = {
    "同源共享": "共用同一份",
    "同名异版": "同名但内容不同",
    "共享候选": "可共用",
    "字段差异": "设置不兼容",
    "静态通过": "文件检查通过",
    "高竞争": "极易抢活",
    "中重叠": "部分重复",
    "低重叠": "略相似",
    "同名覆盖": "同名冲突",
    "平台字段差异": "设置不兼容",
    "触发词重叠": "容易互相抢活",
    "硬编码路径": "写死了个人路径",
    "脚本缺少执行权限": "脚本还不能运行",
    "循环依赖": "互相卡住了",
    "缺失依赖": "少了前置 Skill",
    "缺失 MCP 依赖": "少了外接工具",
    "指令冲突": "要求互相矛盾",
    "明文密钥风险": "写死了密码风险",
    "疑似明文密钥": "疑似写死了密码",
    "传输不兼容": "连接方式不支持",
    "端口冲突": "抢同一个端口",
    "加载通过": "能看到",
    "加载受阻": "看不到",
    "加载有风险": "可能有问题"
};
const uiLabel = text => isPlain() ? (uiStatusMap[text] || text) : text;
const uiTextPairs = [
    // Longest phrases first
    ["版本锁基线", "标准校验记录"], ["锁基线", "标准校验记录"], ["锁文件", "锁定记录"],
    ["版本锁", "防改锁"], ["基线", "标准记录"],
    ["SHA-256 修订哈希", "文件夹校验码"], ["目录树指纹", "文件夹校验码"],
    ["修订哈希", "校验码"], ["SHA-256", "防篡改校验"], ["指纹", "校验码"],
    ["哈希校验", "完整性校验"], ["已漂移", "有改动"], ["漂移", "有改动"],
    ["静默变更", "悄悄改动"],
    ["逆序回滚", "整组一键还原"], ["自动回滚", "自动还原"], ["回滚", "撤回还原"],
    ["原子变更", "一步到位修改"], ["原子替换", "一步到位替换"],
    ["快照", "自动备份"], ["事务", "操作记录"],
    ["已完成原地脱敏", "已隐去密码"], ["原地脱敏", "隐去密码"],
    ["脱敏同步", "安全同步"], ["已脱敏", "已隐去密码"],
    ["脱敏", "隐去密码"], ["零明文", "不含明文密码"], ["二次解析", "写完复查格式"],
    ["疑似明文凭证", "疑似写死的密码"], ["明文凭证", "写死的密码"],
    ["疑似明文密钥", "疑似写死的密码"], ["明文密钥", "写死的密码"],
    ["合并更新", "只改这一项"],
    ["重叠簇", "功能太像的分组"], ["功能重叠", "功能重复"],
    ["触发词重叠", "容易互相抢活"], ["高竞争", "极易抢活"], ["同驻", "同时装在"],
    ["相似度", "相像度"], ["阈值", "标准线"],
    ["独占切换", "只用这一组"], ["增量启用", "只补缺的"],
    ["正向触发", "该启动时能启动"], ["反向排斥", "不该启动时不乱动"],
    ["边界竞争", "相似提问选对它"], ["边界用例", "对比测试"], ["测试用例", "考题"],
    ["重新回归测试", "重新复查"], ["回归测试", "复查测试"], ["回归", "复查"],
    ["测试集", "考题组"], ["隔离临时目录", "独立沙盘"], ["隔离执行", "单独沙盘运行"],
    ["用例", "考题"], ["竞品", "易混淆 Skill"], ["校验命令", "自动检查命令"],
    ["Frontmatter 扩展字段", "开头额外设置项"], ["Frontmatter", "开头设置"],
    ["扩展字段", "额外设置项"], ["字段差异", "设置不兼容"],
    ["描述预算上限", "简介字数上限"], ["描述预算", "简介字数上限"], ["描述字符", "简介字数"],
    ["上下文开销", "AI 记忆占用"], ["上下文占用", "AI 记忆占用"], ["上下文", "AI 记忆空间"],
    ["截断风险", "太长会被砍掉"], ["截断", "被砍掉"], ["重型 Skill", "占空间大的 Skill"],
    ["元数据", "开头简介"], ["引用文件", "附页文件"], ["嵌套引用", "多层附页"],
    ["文件头", "开头设置"], ["篇幅", "内容长度"],
    ["能力数据库", "平台规则库"], ["能力画像", "平台说明"],
    ["热重载", "改完何时生效"], ["热更新", "改完何时生效"],
    ["加载优先级", "优先用哪份"], ["作用域", "生效范围"],
    ["用户级", "全电脑通用"], ["项目级", "仅当前项目"],
    ["软链接", "快捷方式"], ["解除链接", "取消快捷方式"], ["解链", "取消快捷方式"],
    ["硬编码路径", "写死了个人路径"], ["硬编码", "写死"],
    ["脚本缺少执行权限", "脚本还不能运行"], ["可执行权限", "运行权限"], [" +x", " 运行权限"],
    ["循环依赖", "互相卡住了"], ["前置 Skill", "要先装的 Skill"],
    ["指令冲突", "要求互相矛盾"], ["规则文件", "全局规则文档"],
    ["解释器", "配套软件"], ["运行时", "配套环境"], ["命令行工具", "电脑工具"],
    ["环境变量引用", "电脑环境变量（更安全）"], ["占位符", "安全代号"],
    ["传输协议", "连接方式"], ["传输不兼容", "连接方式不支持"], ["协议兼容", "连接方式兼容"],
    ["端口冲突", "抢同一个端口"], ["端点", "地址"],
    ["MCP Server", "外接工具"], ["同名异版", "同名但内容不同"], ["同名覆盖", "同名冲突"],
    ["同源共享", "共用同一份"], ["共享候选", "可共用"], ["适配副本", "兼容版"],
    ["同步副本", "更新副本"], ["独立安装", "单独复制"], ["共享链接", "直接共用"],
    ["静态通过", "文件检查通过"], ["静态检查", "文件检查"],
    ["加载验证", "AI 能否看到"], ["执行验证", "能否真跑通"],
    ["内置预设", "自带支持"], ["预设", "现成支持"],
    ["CLI", "命令行"], ["PATH", "常用工具目录"],
    ["Layer 2", "第 2 步"], ["Layer 3", "第 3 步"],
    ["退出码", "结束结果"], ["超时", "等待过久"]
];
function uiText(value) {
    let out = String(value ?? "");
    if (!isPlain()) return out;
    for (const [from, to] of uiTextPairs) out = out.replaceAll(from, to);
    return out;
}

let data, scan, records, groupRecords = [], mcpSyncRecords = [], suggestedGroups = [], busy = false, noticeTimer, pendingHeroScan = true;
let appUpdateInfo = null, updateBannerHidden = false, updateCheckScheduled = false, checkingUpdate = false;
const UPDATE_CHECK_INTERVAL_MS = 24 * 60 * 60 * 1000;
let page = "library", tab = "all", query = "", reversed = false, layout = "list";
const at = key => scan.locations.find(x => x.key === key);
const agentByKey = key => (scan.catalog || scan.agents).find(x => x.key === key);
const item = name => scan.skills.find(x => x.name === name);
const entryFor = path => scan.skills.flatMap(s => s.entries).find(e => e.path === path);
const short = path => path?.startsWith(scan.home + "/") ? "~" + path.slice(scan.home.length) : path;
const time = date => new Date(date).toLocaleTimeString("zh-CN", { hour12: false });
const shared = skill => skill.entries.length > 1 && skill.sources === 1;
const disabled = () => records.filter(r => r.state === "applied" && r.plan.request.action === "disable"
    && !entryFor(r.plan.destination));
const status = skill => skill.sources > 1 ? skill.relation :
    skill.issues.some(i => i.blocking) ? "异常" : skill.issues.length ? "需检查" : "正常";
const badge = (text, type = "") => `<span class="badge ${type}">${esc(text)}</span>`;
const lockBadge = state => {
    const [plain, pro, cls] = lockBadgeData[state] || lockBadgeData.unlocked;
    return badge(L(plain, pro), cls);
};
const statusIcon = skill => {
    const text = status(skill);
    return badge(uiLabel(text), ({ "正常": "green", "异常": "red", "同名异版": "purple" })[text] || "amber");
};
const rootIconKey = root => !root ? "folder" : (root.project ? "folder" : (root.key === "shared" ? "shared" : root.agent));
const rootLabel = root => root.key === "codex" ? "Codex" : root.title;
const paths = skill => skill.entries.map(e => e.path).join("\n");

function verificationBadgeForSkill(skill) {
    const checks = Object.values(skill.checks || {});
    if (checks.some(c => c.stale)) return badge("已过期", "amber");
    const failed = checks.find(c => (c.execution || "").startsWith("回归失败") || c.loading === "加载受阻");
    if (failed) return badge(uiText(failed.execution !== "待验证" ? failed.execution : uiLabel(failed.loading)), "red");
    const passed = checks.find(c => (c.execution || "").startsWith("用例通过"));
    if (passed) return badge(uiText(passed.execution), "green");
    const loaded = checks.find(c => c.loading && c.loading !== "待验证");
    if (loaded) return badge(uiLabel(loaded.loading), loaded.loading === "加载通过" ? "green" : "amber");
    return badge("待验证", "muted");
}

function notice(message) {
    clearTimeout(noticeTimer);
    $("#toast").textContent = message;
    $("#toast").classList.add("on");
    noticeTimer = setTimeout(() => $("#toast").classList.remove("on"), 3000);
}

async function load(op = "scan", extra = {}, opts = {}) {
    if (op === "scan" || op === "scope") pendingHeroScan = true;
    data = await rpc(op, extra);
    scan = data.inventory;
    records = data.records || [];
    groupRecords = data.groupRecords || [];
    mcpSyncRecords = data.mcpSyncRecords || [];
    suggestedGroups = data.suggestedGroups || [];
    externalChanged = false;
    if (!prefsBootstrapped && data.prefs) {
        prefsBootstrapped = true;
        if (data.prefs.langMode === "pro" || data.prefs.langMode === "plain") {
            langMode = data.prefs.langMode;
            try { localStorage.setItem("skilldock.langMode", langMode); } catch {}
        }
        if (data.prefs.theme === "dark" || data.prefs.theme === "light") {
            themeMode = data.prefs.theme;
            document.documentElement.dataset.theme = themeMode;
            try { localStorage.setItem("skilldock.themeMode", themeMode); } catch {}
        }
        if (data.prefs.layout === "grid" || data.prefs.layout === "list") {
            layout = data.prefs.layout;
        }
        if (typeof data.prefs.teamCollapsed === "boolean") {
            teamCollapsed = data.prefs.teamCollapsed;
        }
        window.SkillDockPet?.applyRemotePrefs(data.prefs);
    }
    if (!titles[page] && !at(page)) page = "library";
    render(Boolean(opts.preserveScroll));
    scheduleAutoUpdateCheck();
}

const busyEl = $("#busy");
let busyShowTimer = null;
let busyHideTimer = null;
let busyShownAt = 0;
let busyPetActive = false;
let busyBehindNewDialog = false;

if (busyEl) {
    busyEl.addEventListener("cancel", e => e.preventDefault());
    if (busyEl.open) busyShownAt = performance.now();
}

function setBusyText(text) {
    const el = $("#busyText");
    if (el && text) el.textContent = text;
    if (busyPetActive && text) window.SkillDockPet?.setBusy(true, text);
}

function showBusyOverlay(text = "") {
    clearTimeout(busyShowTimer);
    busyShowTimer = null;
    clearTimeout(busyHideTimer);
    busyHideTimer = null;
    const el = $("#busyText");
    if (el && text) el.textContent = text;
    const label = el?.textContent || text || "正在处理…";
    if (!busyPetActive) {
        busyPetActive = true;
        window.SkillDockPet?.setBusy(true, label);
    } else if (text) {
        window.SkillDockPet?.setBusy(true, label);
    }
    if (!busyEl) return;
    const wasLeaving = busyEl.classList.contains("leaving");
    busyEl.classList.remove("leaving");
    const hasModalBehind = Boolean($("#dialog")?.open || $("#cmdPalette")?.open);
    const isModal = busyEl.open && Boolean(busyEl.matches?.(":modal"));
    const needsReopen = !busyEl.open || busyBehindNewDialog || (hasModalBehind && (!isModal || wasLeaving));
    busyBehindNewDialog = false;
    if (needsReopen) {
        if (busyEl.open) busyEl.close();
        try {
            if (typeof busyEl.showModal === "function") busyEl.showModal();
            else busyEl.setAttribute("open", "");
        } catch {
            busyEl.setAttribute("open", "");
        }
        if (!busyShownAt) busyShownAt = performance.now();
    } else if (!busyShownAt) {
        busyShownAt = performance.now();
    }
}

function hideBusyOverlay(immediate = false) {
    clearTimeout(busyShowTimer);
    busyShowTimer = null;
    if (busyPetActive) {
        busyPetActive = false;
        window.SkillDockPet?.setBusy(false);
    }
    if (!busyEl || !busyEl.open) {
        busyShownAt = 0;
        busyBehindNewDialog = false;
        return;
    }
    const reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const elapsed = busyShownAt ? (performance.now() - busyShownAt) : 999;
    const minVisible = (immediate || reduced || busyBehindNewDialog) ? 0 : 260;
    const waitMs = Math.max(0, minVisible - elapsed);
    const finish = () => {
        if (busy) return;
        if (immediate || reduced) {
            busyEl.classList.remove("leaving");
            if (busyEl.open) busyEl.close();
            busyShownAt = 0;
            busyBehindNewDialog = false;
            return;
        }
        busyEl.classList.add("leaving");
        busyHideTimer = setTimeout(() => {
            if (busy) return;
            busyEl.classList.remove("leaving");
            if (busyEl.open) busyEl.close();
            busyShownAt = 0;
            busyBehindNewDialog = false;
        }, 170);
    };
    clearTimeout(busyHideTimer);
    if (waitMs > 0) busyHideTimer = setTimeout(finish, waitMs);
    else finish();
}

async function task(fn, text = "正在读取…", opts = {}) {
    if (busy) return;
    busy = true;
    const silent = Boolean(opts.silent);
    const immediate = Boolean(opts.immediate);
    const delay = typeof opts.delay === "number" ? opts.delay : 140;
    if (!silent) {
        if (immediate) {
            showBusyOverlay(text);
        } else {
            const el = $("#busyText");
            if (el && text) el.textContent = text;
            clearTimeout(busyShowTimer);
            busyShowTimer = setTimeout(() => {
                if (busy) showBusyOverlay();
            }, delay);
        }
    }
    try { await fn(); }
    catch (error) {
        const message = error.message || String(error);
        if ($("#dialog").open) errorMessage(uiText(message));
        else if (!scan) $("#panel").innerHTML = empty("扫描失败", uiText(message)) + button("重新扫描", "scan");
        else showDialog("操作未完成", `<p class="message error">${esc(uiText(message))}</p>`, button("知道了", "close"));
    } finally {
        busy = false;
        hideBusyOverlay();
    }
}

const sideButton = (key, symbol, name, count = "", tone = "") => `
<button ${command("page", key)} class="nav ${page === key ? "current" : ""}" title="${esc(name)}">
    ${icon(symbol, 16)}<span>${esc(name)}</span>${count !== "" ? `<b class="${tone ? "badge-" + tone : ""}">${count}</b>` : ""}
</button>`;

function render(preserveScroll = false) {
    const n = scan.skills.length;
    const sharedCount = scan.skills.filter(shared).length;
    const groups = scan.groups || [];
    const budget = scan.budget || { agents: [], groups: [] };
    const overlap = scan.overlap || { pairs: [], clusters: [], highCompetitionCount: 0 };
    const ver = scan.verification || { totalSuites: 0, passedPairs: 0, failedPairs: 0, stalePairs: 0 };
    const mcpServers = scan.mcp?.servers || [];
    const mcpConflicts = scan.mcp?.conflicts || [];
    const conflicts = scan.conflicts || [];
    const lockInfo = scan.lockfile || { lockedCount: 0, driftedCount: 0, missingCount: 0, unlockedCount: n, items: [] };
    const issues = scan.skills.filter(s => s.issues.length).length;
    const diagCount = conflicts.length + issues;
    const hasBlocking = conflicts.some(c => c.severity === "high") || scan.skills.some(s => s.issues.some(i => i.blocking));
    const lockAlert = (lockInfo.driftedCount || 0) + (lockInfo.missingCount || 0);
    const budgetAlert = (budget.agents || []).filter(a => a.truncationRisk).length + (overlap.highCompetitionCount || 0);
    const testAlert = (ver.failedPairs || 0) + (ver.stalePairs || 0);
    const testBadge = testAlert || ver.totalSuites || "";
    const testTone = ver.failedPairs > 0 ? "alert" : (ver.stalePairs > 0 ? "warn" : "");
    const teamAlertCount = (scan.registryAlerts || []).filter(a => a.status === "yanked" || a.status === "deprecated").length +
        (scan.policy?.active && !scan.policy?.passed ? scan.policy.violations.filter(v => v.blocking).length : 0);
    const teamBadge = teamAlertCount || (scan.remotes?.length || "");
    const teamTone = (scan.registryAlerts || []).some(a => a.status === "yanked") || (scan.policy?.active && !scan.policy?.passed)
        ? "alert" : (teamAlertCount > 0 ? "warn" : "");
    const agentCount = scan.agents.length;
    const folder = at(page);
    const section = folder ? folder.title : titles[page];
    const project = scan.project?.split("/").at(-1);

    $("#side").innerHTML = `
        <div class="brand">${logo}<span class="brand-sub">V4</span><span id="brandUpdateSlot">${brandUpdateButtonHTML()}</span></div>
        <nav>
          <div class="nav-group-title">${L("日常管理", "Core")}</div>
          ${sideButton("library", "grid", "技能库", n || "")}
          ${sideButton("matrix", "matrix", "兼容矩阵")}
          ${sideButton("groups", "layers", "任务分组", groups.length || "")}
          <div class="nav-group-title">${L("诊断与配置", "Diagnostics")}</div>
          ${sideButton("health", "health", "诊断与冲突", diagCount || "", diagCount ? (hasBlocking ? "alert" : "warn") : "")}
          ${sideButton("budget", "gauge", "预算与重叠", budgetAlert || "", budgetAlert ? "warn" : "")}
          ${sideButton("mcp", "mcp", "MCP 同步", mcpConflicts.length ? mcpConflicts.length : (mcpServers.length || ""), mcpConflicts.length ? "alert" : "")}
          ${sideButton("tests", "flask", "测试中心", testBadge, testTone)}
          <button class="nav-group-toggle" ${command("toggleTeamGroup")} title="展开或收起治理与记录">
            <span>${L("治理与记录", "Governance")}</span>
            <span>${teamCollapsed ? "▸" : "▾"}</span>
          </button>
          ${teamCollapsed ? "" : `
            ${sideButton("locks", "lock", "版本锁定", lockAlert || (lockInfo.lockedCount || ""), lockAlert ? "warn" : "")}
            ${sideButton("team", "repo", "团队与仓库", teamBadge, teamTone)}
            ${sideButton("audit", "audit", "审计与服务", (data.auditEvents?.length || ""))}
            ${sideButton("history", "history", "操作记录")}
          `}
          <div class="line"></div>
          <div class="nav-head">
            <span class="label">安装目录</span>
            <button class="nav-add" ${command("addAgent")} title="添加自定义 Agent">+ 添加</button>
          </div>
          ${scan.locations.map(root => sideButton(
              root.key,
              rootIconKey(root),
              rootLabel(root),
              scan.skills.reduce((sum, s) => sum + s.entries.filter(e => e.root === root.key).length, 0)
          )).join("")}
        </nav>
        <div class="foot">
          ${sideButton("agents", "plug", "Agent 接入", agentCount)}
          <div class="stamp"><i></i>${time(scan.scanned)}</div>
        </div>`;

    let headerButtons = `${button("重新扫描", "scan", "", "", "scan")}${button("导入 Skill", "import", "", "blue", "plus")}`;
    if (page === "agents") {
        headerButtons = button(L("添加自定义 AI", "添加自定义 Agent"), "addAgent", "", "blue", "plus");
    } else if (page === "locks") {
        headerButtons = `${lockInfo.exists ? button(L("清空锁定记录", "清空锁文件"), "unlockAll", "", "danger") : ""}${button("锁定全部技能", "lockAll", "", "blue", "lock")}`;
    } else if (page === "mcp") {
        headerButtons = button("重新盘点 MCP", "scan", "", "blue", "scan");
    } else if (page === "groups") {
        headerButtons = button("新建任务分组", "newGroup", "", "blue", "plus");
    } else if (page === "tests") {
        headerButtons = `${ver.totalSuites > 0 ? button(L("全部复查测试", "全部回归测试"), "runAllTests", "", "blue", "play") : button("重新扫描", "scan", "", "", "scan")}`;
    } else if (page === "budget") {
        headerButtons = `${button("新建任务分组", "newGroup", "", "", "layers")}${button("刷新估算", "scan", "", "blue", "scan")}`;
    } else if (page === "team") {
        headerButtons = `${(scan.remotes || []).length ? button("同步全部源", "syncAllRemotes", "", "", "sync") : ""}${button(L("添加团队源", "订阅私有源"), "openAddRemote", "", "blue", "plus")}`;
    } else if (page === "audit") {
        headerButtons = `${button("配置 Webhook", "openAuditConfig", "", "", "shield")}${button("刷新日志", "refreshAudit", "", "blue", "scan")}`;
    }

    const langToggle = `<div class="langSwitch" role="group" aria-label="术语显示模式" title="一键切换全局术语风格">
        <button class="${isPlain() ? "on" : ""}" ${command("lang", "plain")}>白话</button>
        <button class="${!isPlain() ? "on" : ""}" ${command("lang", "pro")}>专业</button>
    </div>`;
    const themeBtn = `<button class="themeBtn" ${command("toggleTheme")} title="切换浅色 / 深色主题">${themeMode === "dark" ? "浅色" : "深色"}</button>`;

    $("header").innerHTML = `<h1>${esc(section)}</h1>
        <button class="scope" ${command("scopeMenu")} title="切换最近项目或选择扫描范围">${esc(project || "本机")} ${icon("down", 12)}</button>
        <div class="space"></div>
        ${themeBtn}
        ${langToggle}
        ${headerButtons}`;

    const banner = $("#updateBanner");
    if (banner) {
        banner.hidden = !externalChanged;
        if (externalChanged) {
            banner.innerHTML = `<span>检测到本机 Skill 目录有新变化。</span><div class="space"></div>
                ${button("立即刷新", "scan", "", "sm blue", "scan")}
                ${button("忽略", "dismissUpdate", "", "sm flat")}`;
        }
    }
    renderAppUpdateBanner();

    const hasTeam = (scan.remotes || []).length > 0 || teamAlertCount > 0;
    const numColor = themeMode === "dark" ? "#eaf0ff" : "#0D2052";
    const accentColor = themeMode === "dark" ? "#5a8eff" : "#0044FF";
    const stats = [
        ["技能总数", n, "all", false],
        [L("跨 AI 共用", "同源共享"), sharedCount, "shared", false],
        ["待处理问题", diagCount, "health", diagCount > 0],
        ["MCP 服务", mcpServers.length, "mcp", mcpConflicts.length > 0],
        hasTeam ? ["团队告警", teamAlertCount, "team", teamAlertCount > 0] : ["已接 Agent", agentCount, "agents", false]
    ];
    $("#summary").innerHTML = page === "library" ? `<div class="panorama"><canvas aria-hidden="true"></canvas>
        <div class="counts">${stats.map(([label, num, key, accent]) => `<button class="${accent ? "accent" : ""}" ${command("stat", key)}>
        <span>${label}</span>${typePixel(num, 3.6, accent ? accentColor : numColor)}</button>`).join("")}</div></div>` : "";
    const heroCanvas = $(".panorama canvas");
    if (heroCanvas) {
        const triggerScan = pendingHeroScan;
        pendingHeroScan = false;
        landscape(heroCanvas, { scanComplete: triggerScan });
    } else if (typeof stopLandscape === "function") {
        stopLandscape();
    }
    renderToolbar();
    renderPanel(preserveScroll);
    renderBatchBar();
    window.SkillDockPet?.sync(scan, busy);
}

window.addEventListener("resize", () => {
    if ($(".panorama canvas")) landscape($(".panorama canvas"), { resize: true });
});

function renderToolbar() {
    const root = at(page);
    const tabs = page === "library" ? [["all", "全部"], ["shared", L("共用同一份", "同源共享")], ["duplicates", "同名多份"], ["fixable", L("可自动修复", "可辅助修复")], ["disabled", "已停用"]] :
        page === "health" ? [["conflicts", "冲突分析"], ["all", "全部问题"], ["error", "异常"], ["deps", "依赖与安全"], ["notice", "编写建议"]] :
        page === "matrix" ? [["all", "全部"], ["allAgents", "全部已覆盖"], ["diff", L("设置不兼容/缺 MCP", "存在差异/缺 MCP")], ["stale", "待验证/已过期"], ["missing", "部分缺失"]] :
        page === "groups" ? [["groups", "我的分组"], ["suggest", "智能推荐"], ["history", "切换记录"]] :
        page === "budget" ? [["agents", "Agent 预算"], ["overlap", L("功能重复", "功能重叠")], ["clusters", L("重复分组建议", "重叠簇建议")]] :
        page === "mcp" ? [["all", "全部服务"], ["syncHistory", L("同步与撤回", "同步与回滚")], ["conflicts", "风险与冲突"], ["sources", "配置文件"]] :
        page === "tests" ? [["suites", L("考题组与复查", "测试集与回归")], ["runs", "最近运行报告"], ["uncovered", L("未建考题技能", "未建用例技能")]] :
        page === "team" ? [["remotes", "私有源"], ["manifest", "项目锁"], ["policy", L("安全规矩", "权限策略")], ["ci", L("自动体检", "CI 门禁")]] :
        page === "audit" ? [["events", "审计日志"], ["mcpServer", "MCP 服务"]] :
        page === "locks" ? [["all", "全部"], ["attention", L("有改动/缺失", "漂移/缺失")], ["locked", "已锁定"], ["unlocked", "未锁定"]] :
        page === "agents" ? [["all", "全部"], ["active", "已接入"], ["detected", "本机已检测"], ["cn", "国内"], ["global", "国际"]] : [];
    if (tabs.length && !tabs.some(([k]) => k === tab)) tab = tabs[0][0];
    const filters = tabs.map(([key, name]) => `<button ${command("tab", key)} class="tab ${tab === key ? "active" : ""}">${name}</button>`).join("");
    const caption = root ? `<div class="folderTitle" title="${esc(root.path)}">${esc(short(root.path))}</div>
        ${root.status === "已扫描" ? tool("folder", "在访达中显示", "reveal", root.path) : badge(root.status)}` :
        page === "history" ? `<span class="muted">${records.length} 条本机变更</span>` : "";
    const views = (page === "library" && tab !== "disabled") || root;
    const canBatch = (page === "library" && tab !== "disabled") || Boolean(root);
    const placeholder = page === "history" ? "搜索记录" :
        page === "mcp" ? "搜索 MCP / Agent" :
        page === "groups" ? "搜索分组 / Skill" :
        page === "agents" ? "搜索 Agent / 目录" :
        page === "tests" ? L("搜索考题 / Skill", "搜索测试用例 / Skill") : "搜索 Skill";
    $("#toolbar").innerHTML = `<div class="tools">
        ${filters}${caption}<div class="space"></div>
        ${canBatch ? button(batchMode ? "退出批量" : "批量操作", "toggleBatch", "", batchMode ? "sm blue" : "sm") : ""}
        <label class="search">${icon("search", 15)}<input type="search" aria-label="搜索" id="query"
          placeholder="${placeholder}" value="${esc(query)}" autocomplete="off"><kbd>⌘ K</kbd></label>
        ${views ? `<div class="toggle">${tool("list", "列表", "view", "list", layout === "list" ? "chosen" : "")}${tool("grid", "网格", "view", "grid", layout === "grid" ? "chosen" : "")}</div>` : ""}
    </div>`;
}

function empty(title, sub = "") {
    return `<div class="empty">${emptyLogo}<strong>${esc(title)}</strong><span>${esc(sub)}</span></div>`;
}
function skillName(s) {
    return `<span class="skillName" title="${esc(s.name)}">${skillArt(s.name)}<b>${esc(s.name)}</b></span>`;
}
function locationNames(skill) {
    return [...new Set(skill.entries.map(e => e.root))].map(key => {
        const root = at(key);
        return `<span class="rootName" title="${esc(root.path)}">${icon(rootIconKey(root), 14)}
         ${esc(rootLabel(root))}</span>`;
    }).join("");
}
function table(type, headings, rows, extraStyle = "") {
    return `<div class="table ${type}" ${extraStyle ? `style="${extraStyle}"` : ""}><div class="row head">${headings.map((t, idx) =>
        `<div class="${type === "matrix" && idx === 0 ? "sticky-col" : ""}">${t}</div>`).join("")}</div>${rows}</div>`;
}
function drawLibrary(list, nameColumn) {
    if (layout === "grid") {
        return `<div class="cards">${list.map(s => {
            const tok = s.entries[0]?.totalTokens || s.entries[0]?.estimatedTokens || 0;
            const checked = selectedSkills.has(s.name);
            return `<button class="skillCard ${batchMode && checked ? "selected" : ""}" ${batchMode ? command("toggleSelectSkill", s.name) : command("detail", s.name)}>
            <div class="flex">${batchMode ? `<input type="checkbox" class="rowCheck" ${checked ? "checked" : ""} tabindex="-1">` : ""}${skillName(s)}</div>
            <div class="excerpt">${esc(s.entries[0].description || s.issues[0]?.detail)}</div>
            <div class="flex">${statusIcon(s)}${s.lockState && s.lockState !== "unlocked" ? lockBadge(s.lockState) : ""}<div class="space"></div>${tok ? L(`约 ${tok} 字量 · `, `~${tok} tok · `) : ""}${s.entries.length} ${L("个位置", "入口")}</div>
            </button>`;
        }).join("")}</div>`;
    }
    const allChecked = list.length > 0 && list.every(s => selectedSkills.has(s.name));
    const headings = batchMode
        ? [`<input type="checkbox" class="rowCheck" data-do="toggleSelectAll" ${allChecked ? "checked" : ""} aria-label="全选">`, nameColumn, "安装位置", L("位置数", "入口"), "检查与锁定", ""]
        : [nameColumn, "安装位置", L("位置数", "入口"), "检查与锁定", ""];
    return table(batchMode ? "library batch-on" : "library", headings, list.map(s => {
        const checked = selectedSkills.has(s.name);
        return `
        <button class="row item ${batchMode ? "batch-row" : ""} ${batchMode && checked ? "selected" : ""}" ${batchMode ? command("toggleSelectSkill", s.name) : command("detail", s.name)}>
            ${batchMode ? `<input type="checkbox" class="rowCheck" ${checked ? "checked" : ""} tabindex="-1">` : ""}
            ${skillName(s)}<span class="roots">${locationNames(s)}</span>
            <span class="number" title="${esc(paths(s))}">${s.entries.length}</span>
            <span class="flex" style="gap:5px">${statusIcon(s)}${s.registryStatus === "yanked" ? badge(L("已撤回", "yanked"), "red") : (s.registryStatus === "deprecated" ? badge(L("已废弃", "deprecated"), "amber") : "")}${s.lockState === "drifted" ? badge(L("有改动", "漂移"), "amber") : (s.lockState === "locked" ? badge("锁", "green") : "")}</span>
            ${icon("arrow", 15)}
        </button>`;
    }).join(""));
}

function renderBatchBar() {
    const bar = $("#batchBar");
    if (!bar) return;
    if (!batchMode) { bar.hidden = true; return; }
    const count = selectedSkills.size;
    bar.hidden = false;
    bar.innerHTML = `<strong>已选 ${count} 项</strong>
        ${button("批量加入分组", "batchAddGroup", "", "sm")}
        ${button("批量锁定", "batchLock", "", "sm")}
        ${button("批量分发", "batchDistribute", "", "sm blue")}
        <button class="btn sm flat" ${command("clearBatch")}>清空</button>
        <button class="btn sm flat" ${command("toggleBatch")}>完成</button>`;
}

function matrix(list, nameColumn) {
    const stateColor = {
        "静态通过": "green",
        "共享候选": "",
        "无入口": "muted",
        "检查异常": "red",
        "缺少 MCP": "red",
        "字段差异": "amber",
        "多份来源": "purple"
    };
    const activeAgents = scan.agents;
    const cols = `minmax(180px,220px) repeat(${activeAgents.length}, minmax(98px, 1fr)) 122px`;
    const headers = [
        nameColumn,
        ...activeAgents.map(a => `${icon(a.key, 15)} ${esc(a.shortTitle || a.title)}`),
        L("实测结果", "加载/执行验证")
    ];
    const rows = list.map(s => `
        <div class="row item">
            <button class="sticky-col" ${command("detail", s.name)}>${skillName(s)}</button>
            ${activeAgents.map(a => {
                const result = s.checks[a.key] || { status: "无入口" };
                return `<button class="cell" ${command("evidence", s.name)} data-agent="${esc(a.key)}">
                    ${badge(uiLabel(result.status), stateColor[result.status] ?? "amber")}</button>`;
            }).join("")}
            <button class="cell" ${command("openTestsTab", s.name)}>${verificationBadgeForSkill(s)}</button>
        </div>`).join("");
    return `<div class="matrix-wrap">${table("matrix", headers, rows, `--matrix-cols:${cols}`)}</div>`;
}

// MARK: V3.0 Task Groups View
function groupsView(matches) {
    const groups = scan.groups || [];
    const budgetByGroup = new Map((scan.budget?.groups || []).map(b => [b.groupId, b]));

    if (tab === "suggest") {
        const list = suggestedGroups.filter(g => matches(g.name, g.description, ...g.skills));
        if (!list.length) {
            return empty("暂无新的推荐分组", "已根据当前本机安装的 Skill 主题自动检索；也可点击右上角手动新建自定义分组。");
        }
        return `<p class="message" style="margin-top:0">${L("按主题自动帮你分好组，点采纳就能一键切换，省下不少 AI 记忆空间。", "根据本机已安装 Skill 的主题与能力自动聚类生成，采纳后即可按需一键切换并查看预算节省。")}</p>
        <div class="groupGrid">${list.map(g => `<article class="v3Card">
            <div class="flex"><strong>${esc(g.name)}</strong>${badge(g.skills.length + " 个 Skill", "")}<div class="space"></div>${badge("智能推荐", "purple")}</div>
            <p class="advice" style="margin:0">${esc(g.description)}</p>
            <div class="chipRow">${g.skills.slice(0, 12).map(name => `<button class="chipBtn" ${command("detail", name)}>${esc(name)}</button>`).join("")}${g.skills.length > 12 ? badge("+" + (g.skills.length - 12), "muted") : ""}</div>
            <div class="v3CardFoot">
                <div class="space"></div>
                ${button("一键采纳分组", "adoptGroup", g.id, "sm blue", "plus")}
            </div>
        </article>`).join("")}</div>`;
    }

    if (tab === "history") {
        const list = groupRecords.filter(r => matches(r.groupName, r.targetLocation, r.message, r.id));
        if (!list.length) {
            return empty("暂无分组切换记录", L("执行「预览切换」并应用后，所有一步到位的批量改动会记录在此，支持整组一键还原。", "执行「预览切换」并应用后，所有原子变更批次会记录在此，支持一键逆序回滚。"));
        }
        return `<div class="records">${list.map(r => `<article class="record">
            ${icon("layers", 18)}
            <div class="recordInfo">
                <div class="flex" style="gap:6px;flex-wrap:wrap">
                    <strong>${esc(r.groupName)}</strong>
                    ${badge(at(r.targetLocation)?.title || r.targetLocation, "")}
                    ${badge(r.mode === "exclusive" ? L("只用这一组", "独占切换") : L("只补缺的", "增量启用"), "muted")}
                    ${badge(r.transactionIds.length + " 步变更", "muted")}
                </div>
                <span>${esc(uiText(r.message))}</span>
                <small>${new Date(r.date).toLocaleString("zh-CN", { hour12: false })} · ${esc(r.id.slice(0, 8))}</small>
            </div>
            ${badge(stateLabel(r.state), r.state === "failed" ? "red" : (r.state === "applied" ? "green" : "muted"))}
            ${["applied", "partial"].includes(r.state) ? button(L("整组还原", "回滚整组"), "rollbackGroup", r.id, "sm") : ""}
        </article>`).join("")}</div>`;
    }

    const list = groups.filter(g => matches(g.name, g.description, g.id, ...g.skills));
    const intro = `<div class="lockBanner">
        <div>
            <strong>按项目与任务分组按需加载</strong>
            <div class="muted" style="font-size:12px;margin-top:3px">${L("只保留当前要用的 Skill，少占 AI 记忆空间、避免互相抢活；切换全程自动备份，随时一键还原。", "只保留当前任务所需的 Skill，降低 Agent 上下文描述预算占用与自动触发竞争；切换全程走备份快照，随时一键回滚。")}</div>
        </div>
        <div class="flex" style="gap:6px">
            ${badge("已建分组 " + groups.length, "")}
            ${suggestedGroups.length ? button("查看 " + suggestedGroups.length + " 个智能推荐", "tab", "suggest", "sm") : ""}
        </div>
    </div>`;

    if (!list.length) {
        return intro + empty(query ? "没有匹配的任务分组" : "尚未创建任何任务分组",
            "点击右上角「新建任务分组」，或切换到「智能推荐」一键生成分组。");
    }
    return intro + `<div class="groupGrid">${list.map(g => {
        const b = budgetByGroup.get(g.id);
        return `<article class="v3Card">
            <div class="flex">
                <strong>${esc(g.name)}</strong>
                ${badge(g.scope === "project" ? L("仅当前项目", "项目级") : L("全电脑通用", "全局"), g.scope === "project" ? "purple" : "muted")}
                <div class="space"></div>
                ${b ? badge(`省 ${b.reductionPercent}% 描述`, b.reductionPercent >= 40 ? "green" : "") : ""}
            </div>
            ${g.description ? `<p class="advice" style="margin:0">${esc(g.description)}</p>` : ""}
            ${b ? `<div class="muted" style="font:500 11.5px 'SF Mono',Menlo,monospace">
                ${b.installedSkillCount}/${b.skillCount} 就绪 · ${L(`简介 ${b.descriptionChars.toLocaleString()} 字 · 约 ${b.totalTokens.toLocaleString()} 字量`, `描述 ${b.descriptionChars.toLocaleString()} 字符 · 总计 ~${b.totalTokens.toLocaleString()} tok`)}
            </div>` : ""}
            <div class="chipRow">${g.skills.slice(0, 10).map(name => `<button class="chipBtn" ${command("detail", name)}>${esc(name)}</button>`).join("")}${g.skills.length > 10 ? badge("+" + (g.skills.length - 10), "muted") : ""}</div>
            <div class="v3CardFoot">
                ${button("按需切换", "activateGroup", g.id, "sm blue", "play")}
                <div class="space"></div>
                ${tool("edit", "编辑分组", "editGroup", g.id)}
                ${tool("trash", "删除分组", "deleteGroup", g.id)}
            </div>
        </article>`;
    }).join("")}</div>`;
}

// MARK: V3.0 Budget & Functional Overlap View
function budgetView(matches) {
    const budget = scan.budget || { totalSkills: 0, totalDescriptionChars: 0, totalMetadataTokens: 0, totalBodyTokens: 0, totalReferencesTokens: 0, totalAllTokens: 0, agents: [], groups: [] };
    const overlap = scan.overlap || { pairs: [], clusters: [], highCompetitionCount: 0, overlapSkillCount: 0 };

    if (tab === "overlap") {
        const list = (overlap.pairs || []).filter(p => matches(p.skillA, p.skillB, p.riskLevel, p.recommendation, ...p.sharedKeywords, ...p.sharedAgents));
        const banner = `<div class="lockBanner">
            <div>
                <strong>${L("功能重复与自动抢活分析", "功能重叠与自动触发竞争分析")}</strong>
                <div class="muted" style="font-size:12px;margin-top:3px">${L("结合中英文关键词、共用 MCP 与工具、以及是否同时装在同一个 AI 中，评估抢活风险。", "结合中英文语义词、共享 MCP 与工具依赖、以及同 Agent 共现情况评估触发竞争风险。")}</div>
            </div>
            <div class="flex" style="gap:6px">
                ${badge(L("极易抢活 ", "高竞争 ") + (overlap.highCompetitionCount || 0), overlap.highCompetitionCount > 0 ? "red" : "green")}
                ${badge("涉及 Skill " + (overlap.overlapSkillCount || 0), "muted")}
            </div>
        </div>`;
        if (!list.length) {
            return banner + empty("未检测到明显功能重复", "当前各 Skill 的名称、描述与工具边界较为清晰。");
        }
        return banner + `<div class="records">${list.map(p => {
            const cls = p.riskLevel === "高竞争" ? "red" : (p.riskLevel === "中重叠" ? "amber" : "muted");
            return `<article class="record conflictRow">
                <div class="recordInfo">
                    <div class="flex" style="gap:6px;flex-wrap:wrap;margin-bottom:6px">
                        ${badge(uiLabel(p.riskLevel), cls)}
                        ${badge(L(`相像度 ${p.score}%`, `相似度 ${p.score}%`), "navy")}
                        <button class="chipBtn" ${command("detail", p.skillA)}>${esc(p.skillA)}</button>
                        <span class="muted">↔</span>
                        <button class="chipBtn" ${command("detail", p.skillB)}>${esc(p.skillB)}</button>
                        ${p.sharedAgents.length ? badge(L("同时装在 ", "同驻 ") + p.sharedAgents.join("/"), "purple") : ""}
                    </div>
                    <div class="meterWrap" style="max-width:340px;margin:5px 0">
                        <div class="meter"><div class="meterBar ${cls === "red" ? "red" : (cls === "amber" ? "amber" : "")}" style="width:${Math.min(100, p.score)}%"></div></div>
                    </div>
                    <small>共同词：${esc(p.sharedKeywords.join("、") || "-")}${p.sharedTools.length ? " · 共同依赖：" + esc(p.sharedTools.join("、")) : ""}</small>
                    <p class="advice" style="margin:5px 0 0">${esc(uiText(p.recommendation))}</p>
                </div>
                <div class="actionRow" style="margin-top:0;flex-direction:column;gap:6px">
                    ${button("优化简介", "openDescRefine", JSON.stringify({ skill: p.skillA, competitor: p.skillB }), "sm blue", "edit")}
                    ${button(L("对比测试", "边界用例"), "initTests", p.skillA, "sm", "flask")}
                </div>
            </article>`;
        }).join("")}</div>`;
    }

    if (tab === "clusters") {
        const list = (overlap.clusters || []).filter(c => matches(c.title, c.advice, ...c.skills, ...c.topKeywords));
        if (!list.length) {
            return empty("暂无重复功能分组", "仅当多对 Skill 比较相像（≥36%）时才会自动聚在一起，并给出分开使用的建议。");
        }
        return `<div class="groupGrid">${list.map(c => `<article class="v3Card">
            <div class="flex"><strong>${esc(uiText(c.title))}</strong><div class="space"></div>${badge(`平均相像度 ${c.avgScore}%`, "amber")}</div>
            <div class="chipRow">${c.skills.map(name => `<button class="chipBtn" ${command("detail", name)}>${esc(name)}</button>`).join("")}</div>
            <p class="advice" style="margin:0">${esc(uiText(c.advice))}</p>
            <div class="v3CardFoot">
                <div class="space"></div>
                ${button("转为任务分组", "groupFromCluster", JSON.stringify({ name: c.title.replace(" 重叠簇", ""), skills: c.skills }), "sm blue", "layers")}
            </div>
        </article>`).join("")}</div>`;
    }

    // Default tab: Per-Agent Context & Description Budget
    const baseline = `<div class="lockBanner">
        <div>
            <strong>${L(`本机全部 Skill 占用的 AI 记忆空间（共 ${budget.totalSkills} 个）`, `本机全量上下文开销基线（${budget.totalSkills} 个 Skill）`)}</strong>
            <div class="muted" style="font-size:12px;margin-top:3px">${L(`简介总计 ${budget.totalDescriptionChars.toLocaleString()} 字 · 开头简介约 ${budget.totalMetadataTokens.toLocaleString()} · 正文约 ${budget.totalBodyTokens.toLocaleString()} · 附页约 ${budget.totalReferencesTokens.toLocaleString()} 字量`, `描述总计 ${budget.totalDescriptionChars.toLocaleString()} 字符 · 元数据 ~${budget.totalMetadataTokens.toLocaleString()} tok · 正文 ~${budget.totalBodyTokens.toLocaleString()} tok · 引用文件 ~${budget.totalReferencesTokens.toLocaleString()} tok`)}</div>
        </div>
        ${badge(L(`全部合计约 ${budget.totalAllTokens.toLocaleString()} 字量`, `全量总计 ~${budget.totalAllTokens.toLocaleString()} tok`), "navy")}
    </div>`;

    const list = (budget.agents || []).filter(a => matches(a.agentTitle, a.agent, a.loadImpactLevel, a.advice, ...a.topHeavySkills.map(s => s.name)));
    if (!list.length) return baseline + empty("没有匹配的 Agent 预算数据");

    return baseline + `<div class="budgetGrid">${list.map(a => {
        const pct = Math.round((a.descriptionUtilization || 0) * 100);
        const barPct = Math.min(100, pct);
        const levelCls = a.loadImpactLevel === "超限" ? "red" : (a.loadImpactLevel === "高" ? "amber" : (a.loadImpactLevel === "低" ? "green" : ""));
        return `<article class="v3Card">
            <div class="flex">
                ${icon(a.agent, 18)}<strong>${esc(a.agentTitle)}</strong>
                <div class="space"></div>
                ${badge(L("负担：", "负载：") + a.loadImpactLevel, levelCls)}
                ${a.truncationRisk ? badge(L("太长会被砍掉", "截断风险"), "red") : ""}
            </div>
            <div class="meterWrap">
                <div class="meterMeta">
                    <span>${L("简介字数 ", "描述字符 ")}${a.descriptionChars.toLocaleString()} / ${a.maxDescriptionChars.toLocaleString()}</span>
                    <span>${pct}%</span>
                </div>
                <div class="meter"><div class="meterBar ${levelCls}" style="width:${barPct}%"></div></div>
            </div>
            <div class="meterMeta" style="margin-top:2px">
                <span>${L(`已装 ${a.installedCount} / 建议不超过 ${a.recommendedMaxSkills} 个`, `已加载 ${a.installedCount} / 建议 ≤${a.recommendedMaxSkills} 个`)}</span>
                <span>${L(`合计约 ${a.totalTokens.toLocaleString()} 字量`, `总计 ~${a.totalTokens.toLocaleString()} tok`)}</span>
            </div>
            <div class="muted" style="font:500 11px 'SF Mono',Menlo,monospace">
                ${L("开头简介 ", "元数据 ")}${a.metadataTokens.toLocaleString()} · 正文 ${a.bodyTokens.toLocaleString()} · ${L("附页 ", "引用 ")}${a.referencesTokens.toLocaleString()}
            </div>
            <p class="advice" style="margin:2px 0">${esc(uiText(a.advice))}</p>
            ${a.topHeavySkills.length ? `<div class="heavyList">
                <span class="label">${L("最占记忆的前 ", "上下文占用 TOP ")}${a.topHeavySkills.length}${L(" 个", "")}</span>
                ${a.topHeavySkills.map(h => `<button class="heavyRow" ${command("detail", h.name)}>
                    <span>${esc(h.name)}</span>
                    <small>${h.descriptionChars}字 · ${L(`约 ${h.totalTokens.toLocaleString()} 字量`, `~${h.totalTokens.toLocaleString()} tok`)}</small>
                </button>`).join("")}
            </div>` : ""}
            ${(a.truncationRisk || a.loadImpactLevel === "超限" || a.loadImpactLevel === "高") ? `<div class="v3CardFoot">
                <div class="space"></div>
                ${(scan.groups || []).length
                    ? button("按分组切换降负", "quickBudgetGroup", a.agent, "sm blue", "layers")
                    : (suggestedGroups.length
                        ? button("采纳推荐分组降负", "quickAdoptBudgetGroup", a.agent, "sm blue", "layers")
                        : button("新建分组降负", "newGroup", "", "sm blue", "layers"))}
            </div>` : ""}
        </article>`;
    }).join("")}</div>`;
}

// MARK: V3.0 Upgraded MCP Sync & Audit View
function mcpView(matches) {
    const mcp = scan.mcp || { servers: [], sources: [], conflicts: [] };
    const skillDepsByMCP = new Map();
    for (const s of scan.skills) {
        for (const e of s.entries) {
            for (const dep of (e.mcpDeps || [])) {
                const k = dep.toLowerCase();
                if (!skillDepsByMCP.has(k)) skillDepsByMCP.set(k, new Set());
                skillDepsByMCP.get(k).add(s.name);
            }
        }
    }

    if (tab === "syncHistory") {
        const list = mcpSyncRecords.filter(r => matches(r.serverName, r.sourceAgent, r.targetAgentTitle, r.targetPath, r.message));
        if (!list.length) {
            return empty("暂无 MCP 同步记录", "在「全部服务」中点击任意 MCP 的「安全同步」，系统会自动备份目标配置并在此提供按 Agent 单独还原。");
        }
        return `<div class="records">${list.map(r => `<article class="record">
            ${icon(r.targetAgent, 18)}
            <div class="recordInfo">
                <div class="flex" style="gap:6px;flex-wrap:wrap">
                    <strong>${esc(r.serverName)}</strong>
                    ${badge(`${r.sourceAgent} → ${r.targetAgentTitle}`, "")}
                    ${badge(r.targetFormat.toUpperCase(), "muted")}
                    ${r.redactedSecrets.length ? badge(`已隐去 ${r.redactedSecrets.length} 处密码`, "amber") : badge("不含明文密码", "green")}
                </div>
                <span>${esc(short(r.targetPath))}</span>
                <small>${new Date(r.date).toLocaleString("zh-CN", { hour12: false })} · ${esc(uiText(r.message))}</small>
            </div>
            ${badge(stateLabel(r.state), r.state === "failed" ? "red" : (r.state === "applied" ? "green" : "muted"))}
            ${r.state === "applied" ? button(L("单独还原", "单独回滚"), "rollbackMCPSync", r.id, "sm") : ""}
            ${tool("folder", "定位配置文件", "reveal", r.targetPath)}
        </article>`).join("")}</div>`;
    }

    if (tab === "conflicts") {
        const list = mcp.conflicts.filter(c => matches(c.kind, c.server, c.detail, ...c.agents));
        if (!list.length) {
            return empty("未发现 MCP 配置冲突或写死密码风险", "已核对不同 AI 的同名设置是否一致、连接方式是否支持、是否抢端口，以及是否直接写了明文密码。");
        }
        return `<div class="records">${list.map(c => {
            const [sevText, sevCls] = severityMap[c.severity] || ["提示", ""];
            let actionBtns = "";
            if (c.kind === "明文密钥风险" && c.agents.length) {
                const srv = mcp.servers.find(s => s.name.toLowerCase() === c.server.toLowerCase() && s.agent === c.agents[0]);
                const payload = JSON.stringify({ name: c.server, agent: c.agents[0], scope: srv?.scope || "user" });
                actionBtns += button("一键隐去密码", "sanitizeMCP", payload, "sm danger", "wrench");
            } else if (c.kind === "配置不一致") {
                actionBtns += c.agents.slice(0, 3).map(ak => {
                    const srv = mcp.servers.find(s => s.name.toLowerCase() === c.server.toLowerCase() && s.agent === ak);
                    const ag = agentByKey(ak);
                    const payload = JSON.stringify({ name: c.server, agent: ak, scope: srv?.scope || "user" });
                    return button(`以 ${ag?.shortTitle || ak} 为准同步`, "openMCPSync", payload, "sm blue", "sync");
                }).join("");
            } else if (c.kind === "端口冲突") {
                const candidate = mcp.servers.find(s => c.agents.includes(s.agent) && s.port != null);
                if (candidate) {
                    const payload = JSON.stringify({ name: candidate.name, agent: candidate.agent, scope: candidate.scope });
                    actionBtns += button("换空闲端口", "reassignMCPPort", payload, "sm blue", "wrench");
                }
                const firstPath = candidate?.configPath || mcp.servers.find(s => c.agents.includes(s.agent))?.configPath;
                if (firstPath) actionBtns += button("打开配置文件", "reveal", firstPath, "sm", "folder");
            } else if (c.kind === "传输不兼容") {
                const paths = [...new Set(mcp.servers.filter(s => c.agents.includes(s.agent)).map(s => s.configPath))];
                actionBtns += paths.slice(0, 1).map(p => button("打开配置文件", "reveal", p, "sm", "folder")).join("");
            }
            return `<article class="record conflictRow">
                <div class="recordInfo">
                    <div class="flex" style="margin-bottom:6px">
                        ${badge(sevText, sevCls)}${badge(uiLabel(c.kind), "navy")}<strong>${esc(c.server)}</strong>
                    </div>
                    <p class="reasonText" style="margin:4px 0">${esc(uiText(c.detail))}</p>
                    <small>${esc(uiText(c.advice))}</small>
                    ${actionBtns ? `<div class="actionRow">${actionBtns}</div>` : ""}
                </div>
            </article>`;
        }).join("")}</div>`;
    }

    if (tab === "sources") {
        const list = mcp.sources.filter(src => matches(src.agentTitle, src.path, src.format, src.status));
        if (!list.length) {
            return empty("未发现已接入 AI 的 MCP 配置文件", "支持自动读写常见的 JSON（Claude/Cursor/Gemini/OpenCode/WorkBuddy）、TOML（Codex/Kimi）和 YAML（Goose/Continue）配置文件。");
        }
        return `<div class="records">${list.map(src => `<article class="record">
            ${icon(src.agent, 18)}
            <div class="recordInfo">
                <strong>${esc(src.agentTitle)}</strong> · ${badge(src.scope === "project" ? "仅当前项目" : "全电脑通用", src.scope === "project" ? "" : "muted")}
                ${badge(src.format.toUpperCase(), "muted")}
                <span>${esc(short(src.path))}</span>
                ${src.issue ? `<small style="color:#b01f32">${esc(src.issue)}</small>` : `<small>已识别 ${src.serverCount} 个 MCP 服务</small>`}
            </div>
            ${badge(src.status, src.issue ? "red" : (src.serverCount > 0 ? "green" : "muted"))}
            ${tool("folder", "在访达中显示", "reveal", src.path)}
        </article>`).join("")}</div>`;
    }

    const list = mcp.servers.filter(s => matches(s.name, s.agentTitle, s.transport, s.endpoint, s.configPath));
    const intro = `<p class="message" style="margin-top:0">${L("跨格式安全同步：自动把一种 AI 的外接工具设置搬到另一种 AI（保留原本内容与注释，只改这一项）；同步前自动把写死的密码换成安全代号，自动备份原文件，随时可以按单个 AI 还原。", "跨格式脱敏同步：支持 JSON / TOML / YAML 之间保留原字段与注释的精准合并同步；同步前自动剥离明文密钥为 ${ENV_VAR}，备份原文件并支持按 Agent 单独回滚。")}</p>`;
    if (!list.length) {
        return intro + empty(query ? "没有匹配的 MCP 服务" : "当前未发现已配置的外接工具（MCP）",
            "已扫描本机 " + mcp.sources.length + " 个配置文件；如使用其他 AI，可在「Agent 接入」打开对应支持。");
    }
    return intro + `<div class="records">${list.map(s => {
        const usedBy = [...(skillDepsByMCP.get(s.name.toLowerCase()) || [])];
        const syncPayload = JSON.stringify({ name: s.name, agent: s.agent, scope: s.scope });
        return `<article class="record">
            ${icon(s.agent, 20)}
            <div class="recordInfo">
                <div class="flex" style="gap:6px;flex-wrap:wrap">
                    <strong>${esc(s.name)}</strong>
                    ${badge(s.agentTitle, "")}
                    ${badge(s.transport, s.transportSupported ? "green" : "red")}
                    ${badge(s.format.toUpperCase(), "muted")}
                    ${s.scope === "project" ? badge("仅当前项目", "purple") : ""}
                    ${!s.enabled ? badge("已禁用", "muted") : ""}
                    ${s.plaintextSecrets.length ? badge("疑似写死密码(" + s.plaintextSecrets.length + ")", "red") : ""}
                </div>
                <span title="${esc(s.endpoint)}"><code>${esc(s.endpoint)}</code></span>
                <small>${esc(short(s.configPath))}${s.envKeys.length ? " · 环境变量: " + esc(s.envKeys.join(", ")) : ""}${s.port ? " · 端口 " + s.port : ""}${usedBy.length ? " · 被这些 Skill 用到: " + esc(usedBy.join("、")) : ""}</small>
            </div>
            ${s.plaintextSecrets.length ? button(L("隐去密码", "一键脱敏"), "sanitizeMCP", syncPayload, "sm danger", "wrench") : ""}
            ${button("配置片段", "openMCPSnippet", syncPayload, "sm")}
            ${button(L("安全同步", "脱敏同步"), "openMCPSync", syncPayload, "sm blue", "sync")}
            ${tool("folder", "定位配置文件", "reveal", s.configPath)}
        </article>`;
    }).join("")}</div>`;
}

// MARK: V3.0 Test Center View
function testsView(matches) {
    const ver = scan.verification || { totalSuites: 0, totalCases: 0, verifiedPairs: 0, passedPairs: 0, failedPairs: 0, stalePairs: 0, suites: [], latestRuns: [] };
    const banner = `<div class="lockBanner">
        <div>
            <strong>${L("三层验证与复查测试中心", "三层验证与触发/执行回归中心")}</strong>
            <div class="muted" style="font-size:12px;margin-top:3px">${L("关联 Skill 文件校验码与 Agent 版本：一旦 SKILL.md 或目录文件变动，上次测试结果会自动标记为「已过期」。", "关联 Skill 内容指纹与 Agent 版本：一旦 SKILL.md 或目录文件变动，历史验证结论自动标记为「已过期」。")}</div>
        </div>
        <div class="flex" style="gap:6px;flex-wrap:wrap">
            ${badge(L("已测试 ", "测试集 ") + ver.totalSuites, "")}
            ${badge("通过 " + ver.passedPairs, "green")}
            ${badge("失败 " + ver.failedPairs, ver.failedPairs > 0 ? "red" : "muted")}
            ${badge("已过期 " + ver.stalePairs, ver.stalePairs > 0 ? "amber" : "muted")}
        </div>
    </div>`;

    if (tab === "runs") {
        const list = (ver.latestRuns || []).filter(r => matches(r.skillName, r.agentTitle, r.overallStatus, r.loadingStatus));
        if (!list.length) {
            return banner + empty("暂无测试运行记录", "在「考题组与复查」或「未建考题技能」中运行一次验证即可在此查看三层报告。");
        }
        return banner + `<div class="records">${list.map(r => {
            const skill = item(r.skillName);
            const isStale = skill?.checks?.[r.agent]?.stale;
            const cls = isStale ? "amber" : (r.overallStatus === "通过" ? "green" : (r.overallStatus === "失败" ? "red" : "amber"));
            return `<article class="record">
                <div>${skillArt(r.skillName)}</div>
                <button class="recordInfo" ${command("viewTestRun", r.id)}>
                    <div class="flex" style="gap:6px;flex-wrap:wrap">
                        <strong>${esc(r.skillName)}</strong>
                        ${badge(r.agentTitle + (r.agentVersion ? " v" + r.agentVersion : ""), "")}
                        ${badge(L("AI 能否看到：", "加载：") + uiLabel(r.loadingStatus), r.loadingStatus === "加载通过" ? "green" : (r.loadingStatus === "加载受阻" ? "red" : "amber"))}
                        ${badge(`考题 ${r.passedCount}/${r.caseResults.length}`, r.failedCount === 0 ? "green" : "red")}
                        ${isStale ? badge("文件已变更·需重测", "amber") : ""}
                    </div>
                    <small>${new Date(r.date).toLocaleString("zh-CN", { hour12: false })} · 耗时 ${r.durationMs}ms · 校验码 ${esc(r.skillDigest.slice(0, 10))}</small>
                </button>
                ${badge(isStale ? "已过期" : r.overallStatus, cls)}
                ${button("重跑", "runTests", JSON.stringify({ skillName: r.skillName, agent: r.agent }), "sm", "play")}
            </article>`;
        }).join("")}</div>`;
    }

    if (tab === "uncovered") {
        const covered = new Set((ver.suites || []).map(s => s.skillName));
        const list = scan.skills.filter(s => !covered.has(s.name) && matches(s.name, s.entries[0]?.description || ""));
        if (!list.length) {
            return banner + empty("所有已安装 Skill 均已建好考题组", "可切换到「考题组与复查」运行全部复查测试。");
        }
        return banner + `<div class="records">${list.map(s => `<article class="record">
            <div>${skillArt(s.name)}</div>
            <div class="recordInfo">
                <strong>${esc(s.name)}</strong>
                <span>${esc(s.entries[0]?.description || "暂无描述")}</span>
            </div>
            ${button("一键生成考题", "initTests", s.name, "sm blue", "flask")}
            ${button("仅测加载", "runTests", JSON.stringify({ skillName: s.name, agent: "" }), "sm")}
        </article>`).join("")}</div>`;
    }

    // Default tab: suites
    const list = (ver.suites || []).filter(s => matches(s.skillName, ...s.cases.map(c => c.title + " " + c.prompt)));
    if (!list.length) {
        return banner + empty("尚未建立考题组", "切换到「未建考题技能」点击「一键生成考题」，自动生成「该启动时能启动 / 不该启动时不乱动 / 相似提问选对它 / 实际运行检查」四类题目。");
    }
    return banner + `<div class="records">${list.map(suite => {
        const skill = item(suite.skillName);
        const latestRun = (ver.latestRuns || []).find(r => r.skillName === suite.skillName);
        const kindCounts = suite.cases.reduce((acc, c) => { acc[c.kind] = (acc[c.kind] || 0) + 1; return acc; }, {});
        const kindSummary = Object.entries(kindCounts).map(([k, v]) => `${caseKindLabel(k)} ${v}`).join(" · ");
        return `<article class="record">
            <div>${skillArt(suite.skillName)}</div>
            <div class="recordInfo">
                <div class="flex" style="gap:6px;flex-wrap:wrap">
                    <strong>${esc(suite.skillName)}</strong>
                    ${badge(suite.cases.length + " 道考题", "muted")}
                    ${skill ? verificationBadgeForSkill(skill) : badge("未安装", "red")}
                </div>
                <span>${esc(kindSummary)}</span>
                <small>${latestRun ? `最近运行：${latestRun.agentTitle} · ${new Date(latestRun.date).toLocaleString("zh-CN", { hour12: false })} (${latestRun.passedCount}/${latestRun.caseResults.length})` : "尚未运行复查测试"}</small>
            </div>
            ${button("运行验证", "runTests", JSON.stringify({ skillName: suite.skillName, agent: "" }), "sm blue", "play")}
            ${button("编辑考题", "editTestSuite", suite.skillName, "sm")}
            ${latestRun ? button("报告", "viewTestRun", latestRun.id, "sm flat") : ""}
            ${tool("trash", "删除考题组", "deleteTestSuite", suite.skillName)}
        </article>`;
    }).join("")}</div>`;
}

function health(list, nameColumn) {
    return table("health", [nameColumn, "检查发现", "优先级", ""], list.map(s => `
        <button class="row item" ${command("issues", s.name)}>
            ${skillName(s)}
            <span class="reason">${esc([...new Set(s.issues.map(i => uiLabel(i.kind)))].join("、"))}</span>
            <span>${s.issues.some(i => i.blocking) ? badge("异常", "red") : badge("提醒", "amber")}</span>
            ${icon("arrow", 15)}
        </button>`).join(""));
}

function conflictActions(c) {
    const btns = [];
    const skills = (c.skills || []).map(name => item(name)).filter(Boolean);
    const mcpServers = scan.mcp?.servers || [];

    if (c.kind === "同名覆盖" && skills[0]) {
        if (skills[0].sources > 1) {
            btns.push(button("对比差异并统一", "openCompareFor", skills[0].name, "sm blue"));
        }
        btns.push(button("管理入口", "detail", skills[0].name, "sm"));
    } else if (c.kind === "平台字段差异" && skills[0]) {
        const s = skills[0];
        const primary = s.entries.find(e => e.digest && !e.link) || s.entries.find(e => e.digest);
        for (const a of scan.agents) {
            const check = s.checks[a.key];
            const rootKey = scan.locations.find(r => r.agent === a.key && !r.project)?.key;
            if (check?.adaptable && primary && rootKey) {
                btns.push(button(`适配到 ${a.shortTitle || a.title}`, "quickAdapt",
                    JSON.stringify({ source: primary.path, target: rootKey }), "sm blue", "wrench"));
            }
        }
    } else if (c.kind === "缺失 MCP 依赖" && skills[0]) {
        const s = skills[0];
        const handled = new Set();
        for (const a of scan.agents) {
            const missing = s.checks[a.key]?.missingMCPs || [];
            for (const dep of missing) {
                const pairKey = `${dep.toLowerCase()}|${a.key}`;
                if (handled.has(pairKey)) continue;
                handled.add(pairKey);
                const existing = mcpServers.find(m => m.name.toLowerCase() === dep.toLowerCase());
                if (existing) {
                    const payload = JSON.stringify({ name: existing.name, agent: existing.agent, scope: existing.scope, preselectTarget: a.key });
                    btns.push(button(`从 ${existing.agentTitle} 同步 ${dep} → ${a.shortTitle || a.title}`, "openMCPSync", payload, "sm blue", "sync"));
                } else {
                    const payload = JSON.stringify({ name: dep, agent: "", targetAgent: a.key, scope: "user" });
                    btns.push(button(`生成 ${a.shortTitle || a.title} 的 ${dep} 配置片段`, "openMCPSnippet", payload, "sm blue"));
                }
            }
        }
    } else if (c.kind === "触发词重叠" && skills.length >= 2) {
        const [a, b] = skills;
        btns.push(button(`停用 ${a.name}`, "quickDisableSkill", a.name, "sm"));
        btns.push(button(`停用 ${b.name}`, "quickDisableSkill", b.name, "sm"));
        btns.push(button("设为单独分组", "groupFromCluster",
            JSON.stringify({ name: `${a.name} 专属组`, skills: [a.name] }), "sm blue", "layers"));
    } else if (c.kind === "指令冲突") {
        for (const s of skills.slice(0, 2)) {
            btns.push(button(`停用 ${s.name}`, "quickDisableSkill", s.name, "sm"));
        }
        const ruleFile = (c.evidence || []).find(p => /CLAUDE\.md|AGENTS\.md|\.cursorrules/i.test(p));
        if (ruleFile) btns.push(button("打开全局规则", "reveal", ruleFile, "sm", "folder"));
    } else if (c.kind === "安全风险" && skills[0]) {
        btns.push(button(`先停用 ${skills[0].name}`, "quickDisableSkill", skills[0].name, "sm danger"));
        if (c.evidence?.[0]) btns.push(button("定位问题文件", "reveal", c.evidence[0], "sm", "folder"));
    } else if (c.kind === "循环依赖") {
        if (skills[0]) {
            btns.push(button(`停用 ${skills[0].name} 解开互卡`, "quickDisableSkill", skills[0].name, "sm"));
            const primaryFile = skills[0].entries.find(e => e.digest)?.real;
            if (primaryFile) btns.push(button("编辑依赖声明", "openFile", primaryFile, "sm", "edit"));
        }
    } else if (c.kind === "缺失依赖") {
        const installedSet = new Set((scan.skills || []).map(s => s.name.toLowerCase()));
        const missingDeps = [...new Set((skills[0]?.entries || []).flatMap(e => e.skillDeps || []))]
            .filter(d => !installedSet.has(d.toLowerCase()));
        let remoteHit = null;
        const regs = data.remoteRegistries || {};
        for (const dep of missingDeps) {
            for (const [rid, reg] of Object.entries(regs)) {
                if ((reg?.skills || []).some(rs => rs.name.toLowerCase() === dep.toLowerCase() && rs.status !== "yanked")) {
                    remoteHit = { remoteId: rid, skill: dep };
                    break;
                }
            }
            if (remoteHit) break;
        }
        if (remoteHit) {
            btns.push(button(`从团队源安装 ${remoteHit.skill}`, "quickPullSkill", JSON.stringify(remoteHit), "sm blue", "sync"));
            btns.push(button("导入本地", "import", "", "sm"));
        } else {
            btns.push(button("导入缺失 Skill", "import", "", "sm blue", "plus"));
            if (skills[0]) btns.push(button("查看依赖详情", "issues", skills[0].name, "sm"));
        }
    } else if (c.kind === "并发与状态风险") {
        const physicalEntry = skills.flatMap(s => s.entries || []).find(e => !e.link && e.digest);
        if (c.id?.startsWith("conc-tmp-") && physicalEntry) {
            const tmpPath = c.id.slice("conc-tmp-".length);
            const payload = JSON.stringify({ path: physicalEntry.path, target: tmpPath });
            btns.push(button("改用隔离临时路径", "fixTmp", payload, "sm blue", "wrench"));
        } else if (c.id?.startsWith("conc-port-") && physicalEntry) {
            const oldPort = c.id.slice("conc-port-".length);
            const payload = JSON.stringify({ path: physicalEntry.path, target: oldPort });
            btns.push(button("隔离固定端口", "fixScriptPort", payload, "sm blue", "wrench"));
        }
        if (c.evidence?.[0]) btns.push(button("定位脚本", "reveal", c.evidence[0], "sm", "folder"));
    } else if (c.kind === "版本已撤回" || c.kind === "版本已废弃") {
        const wantedStatus = c.kind === "版本已撤回" ? "yanked" : "deprecated";
        const alert = (scan.registryAlerts || []).find(a =>
            a.skillName === c.skills?.[0] && a.status === wantedStatus
        );
        if (alert?.replacement) {
            const payload = JSON.stringify({ remoteId: alert.remoteId, skill: alert.replacement });
            btns.push(button(`换成 ${alert.replacement}`, "quickPullSkill", payload, "sm blue", "sync"));
            if (skills[0]) btns.push(button("停用当前", "quickDisableSkill", skills[0].name, "sm"));
        } else if (skills[0]) {
            btns.push(button("先停用", "quickDisableSkill", skills[0].name, "sm danger"));
        }
    }
    return btns.join("");
}

function conflictsView(matches) {
    const list = (scan.conflicts || []).filter(c => matches(c.kind, c.detail, c.advice, ...c.skills));
    if (!list.length) {
        return empty(query ? "没有匹配的冲突项" : "未检测到跨 Skill 或跨平台冲突",
            "已检查互相卡住、少了前置 Skill、同名冲突、容易互相抢活、少了外接工具、要求互相矛盾与安全风险。");
    }
    return `<div class="records">${list.map(c => {
        const [sevText, sevCls] = severityMap[c.severity] || ["提示", ""];
        const acts = conflictActions(c);
        return `<article class="record conflictRow">
            <div class="recordInfo">
                <div class="flex" style="margin-bottom:6px;flex-wrap:wrap">
                    ${badge(sevText, sevCls)}
                    ${badge(uiLabel(c.kind), "navy")}
                    ${c.skills.map(name => `<button class="chipBtn" ${command("detail", name)}>${esc(name)}</button>`).join("")}
                </div>
                <p class="reasonText" style="margin:4px 0">${esc(uiText(c.detail))}</p>
                <small>${esc(uiText(c.advice))}</small>
                ${acts ? `<div class="actionRow">${acts}</div>` : ""}
            </div>
        </article>`;
    }).join("")}</div>`;
}

function locksView(matches) {
    const info = scan.lockfile || { exists: false, items: [], lockedCount: 0, driftedCount: 0, missingCount: 0, unlockedCount: 0 };
    const summaryBar = `<div class="lockBanner">
        <div>
            <strong>${info.exists ? L("防改锁已启用", "版本锁文件已激活") : L("尚未保存标准校验码", "尚未建立版本锁基线")}</strong>
            <div class="muted" style="font-size:12px;margin-top:3px">
                ${info.exists ? `最后更新：${new Date(info.updatedAt).toLocaleString("zh-CN", { hour12: false })} · ${esc(short(info.path))}` : L("点击右上角「锁定全部技能」保存当前所有 Skill 整个文件夹的防篡改校验码。", "点击右上角「锁定全部技能」记录当前所有 Skill 目录树与 SKILL.md 的 SHA-256 指纹。")}
            </div>
        </div>
        <div class="flex" style="gap:6px;flex-wrap:wrap">
            ${badge("一致 " + (info.lockedCount || 0), "green")}
            ${badge(L("有改动 ", "漂移 ") + (info.driftedCount || 0), (info.driftedCount || 0) > 0 ? "amber" : "muted")}
            ${badge("缺失 " + (info.missingCount || 0), (info.missingCount || 0) > 0 ? "red" : "muted")}
            ${badge("未锁 " + (info.unlockedCount || 0), "muted")}
        </div>
    </div>`;

    const list = (info.items || []).filter(it => {
        if (tab === "attention" && !["drifted", "missing"].includes(it.state)) return false;
        if (tab === "locked" && it.state !== "locked") return false;
        if (tab === "unlocked" && it.state !== "unlocked") return false;
        return matches(it.name, it.detail, it.state);
    });
    if (!list.length) {
        return summaryBar + empty("当前筛选下暂无条目", "可切换到「全部」查看所有 Skill 的锁定状态。");
    }
    return summaryBar + `<div class="records">${list.map(it => `<article class="record">
        <div>${skillArt(it.name)}</div>
        <div class="recordInfo">
            <div class="flex" style="gap:7px">
                <strong>${esc(it.name)}</strong>
                ${lockBadge(it.state)}
                ${it.currentVersion ? badge("v" + it.currentVersion, "muted") : ""}
            </div>
            <span>${esc(uiText(it.detail))}</span>
            <small>${it.lockedDigest ? "锁定校验码 " + esc(it.lockedDigest.slice(0, 12)) : "未锁定"}${it.currentDigest ? " · 当前校验码 " + esc(it.currentDigest.slice(0, 12)) : ""}</small>
        </div>
        ${(() => {
            if (it.state !== "missing") return "";
            const disRec = disabled().find(r => r.plan?.name === it.name);
            if (disRec) return button("从记录恢复", "restore", disRec.id, "sm blue");
            const regs = data.remoteRegistries || {};
            for (const [rid, reg] of Object.entries(regs)) {
                if ((reg?.skills || []).some(rs => rs.name.toLowerCase() === it.name.toLowerCase() && rs.status !== "yanked")) {
                    return button("从团队源拉回", "quickPullSkill", JSON.stringify({ remoteId: rid, skill: it.name }), "sm blue", "sync");
                }
            }
            return "";
        })()}
        ${it.state === "drifted" && item(it.name) ? button("看差异", "diffLocked", it.name, "sm blue") : ""}
        ${it.state !== "missing" ? button(it.state === "locked" ? "更新" : "锁定", "lockOne", it.name, "sm") : ""}
        ${it.state !== "unlocked" ? button("解锁", "unlockOne", it.name, "sm flat") : ""}
        ${item(it.name) ? tool("arrow", "查看详情", "detail", it.name) : ""}
    </article>`).join("")}</div>`;
}

function historyList(stopped, matches) {
    const list = (stopped ? disabled() : records).filter(r => matches(r.plan.name, r.plan.destination, r.id));
    if (!list.length) return empty(query ? "没有匹配的记录" : stopped ? "没有已停用的入口" : "暂无操作记录",
        query ? "试试其他关键词" : "分发、修复、适配、分组切换、停用和恢复操作会记录在这里。");
    return `<div class="records">${list.map(r => {
        const p = r.plan;
        return `<article class="record">
            <div>${skillArt(p.name)}</div>
            <button ${command("record", r.id)} class="recordInfo">
              <strong>${esc(p.name)}</strong> · ${actionLabel(p.request.action)} · ${esc(at(p.location)?.title || p.location)}
              <span>${esc(short(p.destination))}</span>
              <small>${new Date(r.date).toLocaleString("zh-CN", { hour12: false })}　${esc(uiText(r.message))}</small>
            </button>
            ${badge(stateLabel(r.state), r.state === "failed" ? "red" : "")}
            ${["applied", "pending", "restoring"].includes(r.state) ?
                button(stopped ? "重新启用" : "恢复", "restore", r.id) : button("查看", "record", r.id)}
        </article>`;
    }).join("")}</div>`;
}

function agents(matches = () => true) {
    const catalog = scan.catalog || scan.agents;
    const matchAgent = a => matches(a.title, a.shortTitle || "", a.key, a.userPath, a.projectPath || "", a.region || "");
    const active = catalog.filter(a => a.enabled && matchAgent(a) && (tab === "all" || tab === "active"));
    const inactive = catalog.filter(a => !a.enabled && matchAgent(a));
    const detectedHidden = inactive.filter(a => a.detected && (tab === "all" || tab === "detected"));
    const cnPresets = inactive.filter(a => !a.detected && a.region === "cn" && (tab === "all" || tab === "cn"));
    const globalPresets = inactive.filter(a => !a.detected && a.region !== "cn" && (tab === "all" || tab === "global"));
    const canHide = a => a.builtin && !["codex", "claude"].includes(a.key);

    return `
        <div class="sectionHead">
            <h2>${L("已接入的 AI 助手", "已接入 Agent 与能力画像")}（${active.length}）</h2>
            <span class="muted">${L("内置各家 AI 规则库：记录支持的开头设置、简介字数上限、外接工具格式与优先用哪份", "内置多平台能力数据库，记录 Frontmatter 支持、描述预算上限、MCP 格式/传输与加载优先级")}</span>
        </div>
        ${active.length ? `<div class="agentCards">${active.map(a => {
            const cap = a.capabilities || {};
            return `<article>
            <div class="flex" style="width:100%">
                ${icon(a.key, 20)}<strong>${esc(a.title)}</strong>
                ${a.region === "cn" ? badge("国内", "") : ""}
                <div class="space"></div>
                ${!a.builtin ? badge("自定义", "navy") : (a.detected ? badge("自动检测", "green") : badge("手动启用", ""))}
            </div>
            <div class="label">Skills 目录</div>${fileLine(a.userPath)}
            ${a.projectPath ? `<div class="label">项目内目录</div><code class="muted">${esc(a.projectPath)}</code>` : ""}
            <div class="label">支持情况摘要</div>
            <div class="flex" style="gap:5px;flex-wrap:wrap;margin-top:2px">
                ${badge("MCP " + (cap.mcpFormat || "json").toUpperCase(), "muted")}
                ${badge("最多 " + ((cap.maxDescriptionChars || 16000) / 1000) + "k 字简介", "muted")}
                ${badge((cap.supportedFrontmatter?.length || 6) + " 项设置", "muted")}
            </div>
            <div class="muted" style="font-size:11.5px;margin-top:2px">${a.executable ? esc(short(a.executable)) : "未在常用工具目录找到"} · ${a.config ? esc(short(a.config)) : "无配置"}</div>
            <div class="agentFoot">
                ${a.supportsShared ? badge("支持 .agents 共用", "") : badge("独立目录", "muted")}
                <div class="space"></div>
                ${button(L("查看说明", "能力画像"), "agentCaps", a.key, "flat")}
                ${!a.builtin ? `${tool("edit", "编辑", "editAgent", a.key)}${tool("trash", "移除", "removeAgent", a.key)}` :
                  (canHide(a) ? button("隐藏", "hideAgent", a.key, "flat") : "")}
            </div>
        </article>`;
        }).join("")}</div>` : (tab === "active" || query.trim() ? note("没有符合条件的已接入 Agent。") : "")}

        ${detectedHidden.length ? `
        <div class="sectionHead"><h3>本机已检测到但暂未启用（${detectedHidden.length}）</h3></div>
        <div class="presetGrid">${detectedHidden.map(a => `<div class="presetCard">
            ${icon(a.key, 18)}
            <div class="presetInfo"><strong>${esc(a.title)}</strong><small>${esc(short(a.userPath))}</small></div>
            ${button("启用", "enableAgent", a.key, "sm blue")}
        </div>`).join("")}</div>` : ""}

        ${cnPresets.length ? `
        <div class="sectionHead"><h3>${L("国内 AI 助手", "国内厂家预设")}（${cnPresets.length}）</h3><span class="muted">含 WorkBuddy、DeepSeek、Trae CN、Qoder、通义灵码、文心快码、Kimi、智谱等</span></div>
        <div class="presetGrid">${cnPresets.map(a => `<div class="presetCard">
            ${icon(a.key, 18)}
            <div class="presetInfo"><strong>${esc(a.title)}</strong><small>${esc(short(a.userPath))}</small></div>
            ${button("接入", "enableAgent", a.key, "sm")}
        </div>`).join("")}</div>` : ""}

        ${globalPresets.length ? `
        <div class="sectionHead"><h3>${L("国际 AI 助手", "国际厂家预设")}（${globalPresets.length}）</h3><span class="muted">${L("点「接入」即可一起扫描、检查兼容、看占用和同步外接工具", "点击“接入”即可纳入扫描、兼容矩阵、预算分析与 MCP 同步")}</span></div>
        <div class="presetGrid">${globalPresets.map(a => `<div class="presetCard">
            ${icon(a.key, 18)}
            <div class="presetInfo"><strong>${esc(a.title)}</strong><small>${esc(short(a.userPath))}</small></div>
            ${button("接入", "enableAgent", a.key, "sm")}
        </div>`).join("")}</div>` : ""}

        <div class="sectionHead"><h2>${L("电脑配套软件检查", "本机运行环境探测")}（${(scan.environment || []).filter(r => r.path).length}/${(scan.environment || []).length}）</h2></div>
        <div class="presetGrid">${(scan.environment || []).map(r => `<div class="presetCard">
            <div class="presetInfo"><strong>${esc(r.name)}</strong><small>${r.version ? "v" + esc(r.version) : "未安装"}</small></div>
            ${badge(r.path ? "就绪" : "缺失", r.path ? "green" : "muted")}
        </div>`).join("")}</div>

        <div class="sectionHead"><h2>当前扫描目录（${scan.locations.length}）</h2></div>
        <div class="records">${scan.locations.map(r => `<article class="record">
            ${icon(rootIconKey(r), 18)}
            <button class="recordInfo" ${command("page", r.key)}><strong>${esc(r.title)}</strong>
            <span>${esc(short(r.path))}</span>${r.issue ? `<small>${esc(r.issue)}</small>` : ""}</button>
            ${badge(r.status, r.issue ? "red" : (r.status === "已扫描" ? "green" : "muted"))}
            ${r.status === "已扫描" ? tool("folder", "访达中显示", "reveal", r.path) : ""}
        </article>`).join("")}</div>
        <div class="about-row">
            <p class="about">SKILLDOCK ${esc(data?.appVersion || "4.0.2")} · 跨 AI 团队治理、私有仓库与 MCP 服务平台</p>
            ${button(checkingUpdate ? "正在检查…" : "检查更新", "checkUpdate", "", "sm flat", "sync")}
        </div>`;
}

function renderPanel(preserveScroll = false) {
    const panel = $("#panel");
    const prevScroll = preserveScroll ? panel.scrollTop : 0;
    const prevMatrix = preserveScroll ? panel.querySelector(".matrix-wrap") : null;
    const prevMatrixTop = prevMatrix ? prevMatrix.scrollTop : 0;
    const prevMatrixLeft = prevMatrix ? prevMatrix.scrollLeft : 0;
    const q = query.trim().toLowerCase();
    const matches = (...values) => values.join(" ").toLowerCase().includes(q);
    let contents;
    if (page === "agents") contents = agents(matches);
    else if (page === "groups") contents = groupsView(matches);
    else if (page === "budget") contents = budgetView(matches);
    else if (page === "mcp") contents = mcpView(matches);
    else if (page === "tests") contents = testsView(matches);
    else if (page === "team") contents = teamView(matches);
    else if (page === "audit") contents = auditView(matches);
    else if (page === "locks") contents = locksView(matches);
    else if (page === "health" && tab === "conflicts") contents = conflictsView(matches);
    else if (page === "history" || tab === "disabled") contents = historyList(tab === "disabled", matches);
    else {
        const list = scan.skills.filter(s => {
            if (at(page) && !s.entries.some(e => e.root === page)) return false;
            if (page === "health" && !s.issues.length) return false;
            if (tab === "shared" && !shared(s)) return false;
            if (tab === "duplicates" && s.sources < 2) return false;
            if (tab === "fixable" && !s.entries.some(e => e.fixable)) return false;
            if (tab === "error" && !s.issues.some(i => i.blocking)) return false;
            if (tab === "deps" && !s.issues.some(i => ["dependency", "security"].includes(i.category))) return false;
            if (tab === "notice" && s.issues.some(i => i.blocking)) return false;
            const covered = scan.agents.every(a => (s.checks[a.key]?.evidence?.length || 0) > 0);
            const hasDiff = scan.agents.some(a => ["字段差异", "缺少 MCP", "检查异常"].includes(s.checks[a.key]?.status));
            const isStaleOrUnverified = scan.agents.every(a => {
                const c = s.checks[a.key];
                return !c || c.stale || c.loading === "待验证";
            });
            if ((tab === "allAgents" && !covered) || (tab === "missing" && covered) ||
                (tab === "diff" && !hasDiff) || (tab === "stale" && !isStaleOrUnverified)) return false;
            return matches(s.name, paths(s), ...s.entries.map(e => e.real), ...s.issues.map(i => i.kind));
        });
        if (reversed) list.reverse();
        const head = `<button ${command("sort")}>Skill 名称 <span class="sort">${reversed ? "↓" : "↑"}</span></button>`;
        const view = page === "matrix" ? matrix : page === "health" ? health : drawLibrary;
        contents = list.length ? view(list, head) : empty(query ? "没有匹配的 Skill" : "暂无符合条件的技能",
            query ? "请更换关键词或清空搜索。" : "");
    }
    const alerts = scan.locations.filter(x => x.issue).map(x => x.title + " · " + x.issue);
    if (data.historyError) alerts.push("操作记录读取失败 · " + data.historyError);
    panel.innerHTML = alerts.map(x => `<p class="message error">${esc(x)}</p>`).join("") + contents;
    panel.classList.toggle("matrix-mode", page === "matrix" && !!panel.querySelector(".matrix-wrap"));
    if (!preserveScroll) {
        panel.classList.remove("sd-enter");
        void panel.offsetWidth;
        panel.classList.add("sd-enter");
    }
    panel.scrollTop = prevScroll;
    if (preserveScroll) {
        const nextMatrix = panel.querySelector(".matrix-wrap");
        if (nextMatrix) {
            nextMatrix.scrollTop = prevMatrixTop;
            nextMatrix.scrollLeft = prevMatrixLeft;
        }
    }
}

function go(key, filter = "all") {
    page = key;
    tab = filter;
    query = "";
    batchMode = false;
    selectedSkills.clear();
    if (["locks", "team", "audit", "history"].includes(key) && teamCollapsed) {
        teamCollapsed = false;
        window.saveUIPref?.({ teamCollapsed: "0" });
    }
    closeScopeMenu();
    render();
}
function closeScopeMenu() {
    const menu = $("#scopeMenu");
    if (menu) menu.hidden = true;
}
function toggleScopeMenu() {
    const menu = $("#scopeMenu");
    if (!menu) return;
    if (!menu.hidden) { menu.hidden = true; return; }
    const btn = $(".scope");
    const rect = btn?.getBoundingClientRect() || { left: 260, bottom: 72 };
    const recent = (data.prefs?.recentProjects || []).slice(0, 5);
    menu.style.left = `${Math.max(12, Math.round(rect.left))}px`;
    menu.style.top = `${Math.round(rect.bottom + 6)}px`;
    menu.innerHTML = `
        <div class="menu-label">扫描范围</div>
        <button class="${!scan.project ? "active" : ""}" ${command("clearProject")}><span>仅本机用户目录</span></button>
        ${recent.length ? `<hr><div class="menu-label">最近打开的项目</div>
            ${recent.map(p => `<button class="${scan.project === p ? "active" : ""}" ${command("selectProject", p)} title="${esc(p)}">
                <span>${esc(p.split("/").at(-1) || p)}</span>
                <small>${esc(short(p))}</small>
            </button>`).join("")}` : ""}
        <hr>
        <button ${command("project")}><span>选择其他项目…</span></button>
        <button ${command("scope")}><span>查看当前扫描目录</span></button>`;
    menu.hidden = false;
}

let cmdActiveIdx = 0;
let cmdItems = [];
function openCmdPalette() {
    if (!scan || busy) return;
    const dlg = $("#cmdPalette");
    if (!dlg) return;
    dlg.innerHTML = `
        <div class="cmd-input-wrap">
            ${icon("search", 16)}
            <input type="text" id="cmdInput" placeholder="搜索 Skill、MCP、Agent 或输入命令…" autocomplete="off">
            <kbd>ESC</kbd>
        </div>
        <div class="cmd-list" id="cmdList"></div>
        <div class="cmd-foot"><span>↑ ↓ 选择 · Enter 执行</span><span>SkillDock 全局跳转</span></div>`;
    if (!dlg.open) dlg.showModal();
    cmdActiveIdx = 0;
    renderCmdResults("");
    const inp = $("#cmdInput");
    inp?.focus();
    inp?.addEventListener("input", () => {
        cmdActiveIdx = 0;
        renderCmdResults(inp.value);
    });
    inp?.addEventListener("keydown", e => {
        if (e.key === "ArrowDown") { e.preventDefault(); cmdActiveIdx = Math.min(cmdItems.length - 1, cmdActiveIdx + 1); highlightCmd(); }
        else if (e.key === "ArrowUp") { e.preventDefault(); cmdActiveIdx = Math.max(0, cmdActiveIdx - 1); highlightCmd(); }
        else if (e.key === "Enter" && cmdItems[cmdActiveIdx]) { e.preventDefault(); executeCmd(cmdItems[cmdActiveIdx]); }
    });
}
function renderCmdResults(raw) {
    const q = raw.trim().toLowerCase();
    const groups = [];
    const actions = [
        { group: "快捷操作", label: "重新扫描本机目录", hint: "⌘R", run: () => handle("scan") },
        { group: "快捷操作", label: "导入 Skill 文件夹…", hint: "⌘I", run: () => handle("import") },
        { group: "快捷操作", label: "检查 SkillDock 更新", hint: "v" + (data?.appVersion || "4.0.2"), run: () => handle("checkUpdate") },
        { group: "快捷操作", label: themeMode === "dark" ? "切换为浅色主题" : "切换为深色主题", hint: "主题", run: () => handle("toggleTheme") },
        { group: "快捷操作", label: isPlain() ? "切换为「专业版」术语" : "切换为「白话版」术语", hint: "语言", run: () => handle("lang", isPlain() ? "pro" : "plain") },
        { group: "页面跳转", label: "技能库", hint: "Library", run: () => go("library") },
        { group: "页面跳转", label: "兼容矩阵", hint: "Matrix", run: () => go("matrix") },
        { group: "页面跳转", label: "任务分组", hint: "Groups", run: () => go("groups") },
        { group: "页面跳转", label: "诊断与冲突", hint: "Health", run: () => go("health", "conflicts") },
        { group: "页面跳转", label: "预算与重叠", hint: "Budget", run: () => go("budget") },
        { group: "页面跳转", label: "MCP 同步", hint: "MCP", run: () => go("mcp") },
        { group: "页面跳转", label: "测试中心", hint: "Tests", run: () => go("tests") },
        { group: "页面跳转", label: "版本锁定", hint: "Locks", run: () => go("locks") },
        { group: "页面跳转", label: "团队与仓库", hint: "Team", run: () => go("team") },
        { group: "页面跳转", label: "审计与服务", hint: "Audit", run: () => go("audit") },
        { group: "页面跳转", label: "Agent 接入", hint: "Agents", run: () => go("agents") }
    ].filter(a => !q || a.label.toLowerCase().includes(q) || a.hint.toLowerCase().includes(q));
    groups.push(...actions);
    const matchedSkills = scan.skills.filter(s => !q || s.name.toLowerCase().includes(q) || (s.entries[0]?.description || "").toLowerCase().includes(q)).slice(0, q ? 10 : 5)
        .map(s => ({ group: "Skill", label: s.name, hint: `${s.entries.length} 入口`, run: () => openDetails(s.name) }));
    groups.push(...matchedSkills);
    if (q) {
        const mcps = (scan.mcp?.servers || []).filter(m => m.name.toLowerCase().includes(q) || m.agentTitle.toLowerCase().includes(q)).slice(0, 6)
            .map(m => ({ group: "MCP 服务", label: `${m.name} (${m.agentTitle})`, hint: m.transport, run: () => { go("mcp"); query = m.name; renderPanel(); } }));
        groups.push(...mcps);
        const ags = (scan.catalog || scan.agents).filter(a => a.title.toLowerCase().includes(q) || a.key.toLowerCase().includes(q)).slice(0, 6)
            .map(a => ({ group: "Agent", label: a.title, hint: a.enabled ? "已接入" : "预设", run: () => { go("agents"); query = a.title; renderPanel(); } }));
        groups.push(...ags);
    }
    cmdItems = groups;
    let html = "";
    let lastGroup = "";
    cmdItems.forEach((it, idx) => {
        if (it.group !== lastGroup) { lastGroup = it.group; html += `<div class="cmd-group-label">${esc(lastGroup)}</div>`; }
        html += `<button class="cmd-item ${idx === cmdActiveIdx ? "active" : ""}" data-cmd-idx="${idx}">
            <span>${esc(it.label)}</span><small>${esc(it.hint)}</small>
        </button>`;
    });
    $("#cmdList").innerHTML = html || `<div class="muted" style="padding:18px;text-align:center">没有找到匹配项</div>`;
}
function highlightCmd() {
    document.querySelectorAll("#cmdList .cmd-item").forEach((el, idx) => {
        el.classList.toggle("active", idx === cmdActiveIdx);
        if (idx === cmdActiveIdx) el.scrollIntoView({ block: "nearest" });
    });
}
function executeCmd(it) {
    $("#cmdPalette")?.close();
    it.run();
}

window.onFileDragState = active => {
    const el = $("#dropOverlay");
    if (el) el.hidden = !active;
};
window.onFileDropped = path => {
    if (!scan || !path) return;
    task(async () => distribute(path), "正在解析拖入的 Skill…", { immediate: true });
};
window.onExternalChange = () => {
    if (!scan || busy) return;
    externalChanged = true;
    const banner = $("#updateBanner");
    if (banner) {
        banner.hidden = false;
        banner.innerHTML = `<span>检测到本机 Skill 目录有新变化。</span><div class="space"></div>
            ${button("立即刷新", "scan", "", "sm blue", "scan")}
            ${button("忽略", "dismissUpdate", "", "sm flat")}`;
    }
};
window.menuCommand = code => {
    if (!scan || $("#dialog").open) return;
    if (code === 4) {
        openCmdPalette();
    } else if (code === 1) handle("import");
    else if (code === 2) handle("project");
    else if (code === 3) handle("scan");
    else if (code === 5) handle("checkUpdate");
};
function formatBytes(bytes) {
    const n = Number(bytes || 0);
    if (!Number.isFinite(n) || n <= 0) return "";
    if (n < 1024 * 1024) return (n / 1024).toFixed(1) + " KB";
    return (n / (1024 * 1024)).toFixed(1) + " MB";
}
function brandUpdateButtonHTML() {
    const cur = esc(data?.appVersion || "4.0.2");
    if (checkingUpdate) {
        return `<button class="brand-update is-checking" disabled title="正在检查更新…">检查中</button>`;
    }
    if (appUpdateInfo?.hasUpdate) {
        const latest = esc(appUpdateInfo.latestVersion);
        return `<button class="brand-update has-update" ${command("showAppUpdate")} title="发现新版本 v${latest}（当前 v${cur}），点击查看详情"><span class="dot" aria-hidden="true"></span>有新版</button>`;
    }
    return `<button class="brand-update" ${command("checkUpdate")} title="检查 SkillDock 更新（当前 v${cur}）">更新</button>`;
}
function renderBrandUpdateButton() {
    const slot = $("#brandUpdateSlot");
    if (slot) slot.innerHTML = brandUpdateButtonHTML();
}
function renderAppUpdateBanner() {
    renderBrandUpdateButton();
    const banner = $("#appUpdateBanner");
    if (!banner) return;
    const dismissed = data?.prefs?.dismissedUpdateVersion || "";
    const show = Boolean(appUpdateInfo && appUpdateInfo.hasUpdate && !updateBannerHidden && appUpdateInfo.latestVersion !== dismissed);
    banner.hidden = !show;
    if (!show) return;
    const ver = esc(appUpdateInfo.latestVersion);
    const cur = esc(appUpdateInfo.currentVersion);
    banner.innerHTML = `<span>发现 SkillDock 新版本 <strong>v${ver}</strong>（当前 v${cur}），建议前往 GitHub Releases 更新。</span>
        <div class="space"></div>
        ${button("查看详情", "showAppUpdate", "", "sm")}
        ${button("前往下载", "openReleaseURL", appUpdateInfo.releaseURL || "", "sm blue")}
        ${button("忽略此版本", "dismissAppUpdate", appUpdateInfo.latestVersion, "sm flat")}
        ${button("稍后", "hideAppUpdate", "", "sm flat")}`;
}
function scheduleAutoUpdateCheck() {
    if (updateCheckScheduled || !data) return;
    updateCheckScheduled = true;
    const lastSec = Number(data?.prefs?.lastUpdateCheck || 0);
    if (lastSec > 0 && (Date.now() - lastSec * 1000) < UPDATE_CHECK_INTERVAL_MS) return;
    setTimeout(() => { checkForAppUpdate({ silent: true }); }, 2500);
}
async function openReleaseURL(url) {
    const target = url || appUpdateInfo?.releaseURL || data?.releasesURL || "https://github.com/fjdaj0419/SkillDock/releases/latest";
    try {
        await rpc("openURL", { url: target });
    } catch (err) {
        notice(err?.message || "未能打开下载页面");
    }
}
function openUpdateDetailsDialog(info) {
    const pubDate = info.publishedAt ? new Date(info.publishedAt) : null;
    const pub = (pubDate && !isNaN(pubDate.getTime())) ? pubDate.toLocaleString("zh-CN", { hour12: false }) : "—";
    const rec = info.recommendedAsset;
    const isMac = (info.platform || data?.platform) === "macos";
    const macCmd = "xattr -cr /Applications/SkillDock.app";
    const body = `
        <dl class="update-meta">
            <dt>当前版本</dt><dd>v${esc(info.currentVersion)}</dd>
            <dt>最新版本</dt><dd><strong>v${esc(info.latestVersion)}</strong>${info.releaseName ? " · " + esc(info.releaseName) : ""}</dd>
            <dt>发布时间</dt><dd>${esc(pub)}</dd>
            ${rec ? `<dt>推荐安装包</dt><dd>${esc(rec.name)}${rec.size ? "（" + esc(formatBytes(rec.size)) + "）" : ""}</dd>` : ""}
        </dl>
        ${info.releaseNotes ? `<div class="label">更新说明</div><pre class="release-notes">${esc(info.releaseNotes)}</pre>` : note("该版本未附带更新说明，可前往 GitHub Releases 查看完整详情。")}
        ${isMac ? `${note("macOS 提示：本应用使用开源临时签名，覆盖安装后如首次打开被拦截，请在终端执行一次放行命令：")}
            <div class="update-cmd"><code>${esc(macCmd)}</code>${button("复制命令", "copyText", macCmd, "sm flat", "copy")}</div>` : ""}
    `;
    const actions = [
        button("忽略此版本", "dismissAppUpdate", info.latestVersion, "flat"),
        ...(rec?.downloadURL ? [button("直接下载安装包", "openReleaseURL", rec.downloadURL, "")] : []),
        button("前往 GitHub Releases", "openReleaseURL", info.releaseURL || "", "blue")
    ].join("");
    showDialog(`发现新版本 · SkillDock v${info.latestVersion}`, body, footer(actions), true);
}
async function checkForAppUpdate({ silent = false } = {}) {
    if (checkingUpdate) return;
    checkingUpdate = true;
    renderBrandUpdateButton();
    if (!silent) {
        notice("正在检查更新…");
        if (page === "agents") renderPanel(true);
    }
    try {
        const info = await rpc("checkUpdate");
        const nowSec = Math.floor(Date.now() / 1000);
        if (data) {
            data.prefs = data.prefs || {};
            data.prefs.lastUpdateCheck = nowSec;
        }
        window.saveUIPref?.({ lastUpdateCheck: String(nowSec) });
        appUpdateInfo = info;
        if (info.hasUpdate) {
            if (!silent) {
                updateBannerHidden = false;
                if (data?.prefs?.dismissedUpdateVersion === info.latestVersion) {
                    data.prefs.dismissedUpdateVersion = null;
                    window.saveUIPref?.({ dismissedUpdateVersion: "" });
                }
                renderAppUpdateBanner();
                openUpdateDetailsDialog(info);
            } else {
                updateBannerHidden = false;
                renderAppUpdateBanner();
            }
        } else {
            renderAppUpdateBanner();
            if (!silent) {
                notice(`当前已是最新版本（v${info.currentVersion}）`);
            }
        }
    } catch (err) {
        if (silent) {
            const nowSec = Math.floor(Date.now() / 1000);
            if (data) {
                data.prefs = data.prefs || {};
                data.prefs.lastUpdateCheck = nowSec;
            }
            window.saveUIPref?.({ lastUpdateCheck: String(nowSec) });
            return;
        }
        const msg = err?.message || "无法连接 GitHub 检查更新。";
        showDialog(
            "检查更新失败",
            `${note(msg)}<p class="muted" style="font-size:12px;margin-top:8px">你也可以直接打开 GitHub Releases 页面手动查看最新版本。</p>`,
            footer(button("前往 GitHub Releases", "openReleaseURL", data?.releasesURL || "", "blue"))
        );
    } finally {
        checkingUpdate = false;
        renderBrandUpdateButton();
        if (page === "agents") renderPanel(true);
    }
}
function handle(action, value = "", element) {
    switch (action) {
        case "checkUpdate": return checkForAppUpdate({ silent: false });
        case "showAppUpdate":
            return appUpdateInfo ? openUpdateDetailsDialog(appUpdateInfo) : checkForAppUpdate({ silent: false });
        case "openReleaseURL": return openReleaseURL(value);
        case "hideAppUpdate":
            updateBannerHidden = true;
            return renderAppUpdateBanner();
        case "dismissAppUpdate":
            if (data) {
                data.prefs = data.prefs || {};
                data.prefs.dismissedUpdateVersion = value;
            }
            window.saveUIPref?.({ dismissedUpdateVersion: value });
            renderAppUpdateBanner();
            if ($("#dialog")?.open) $("#dialog").close();
            notice(`已忽略 v${value} 的更新提示`);
            return;
        case "scan": {
            const scanLabel = page === "mcp" ? "正在盘点 MCP 配置…" :
                (page === "budget" ? "正在刷新预算估算…" : "正在扫描本机目录…");
            return task(async () => { await load("scan", {}, { preserveScroll: true }); notice(`扫描完成 · ${scan.skills.length} Skill · ${scan.groups?.length || 0} 分组 · ${scan.mcp?.servers?.length || 0} MCP`); }, scanLabel, { immediate: true });
        }
        case "dismissUpdate":
            externalChanged = false;
            if ($("#updateBanner")) $("#updateBanner").hidden = true;
            return;
        case "scopeMenu": return toggleScopeMenu();
        case "selectProject":
            closeScopeMenu();
            return task(async () => { await load("selectProject", { path: value }); notice("已切换项目 · " + (value.split("/").at(-1) || value)); }, "正在切换项目并扫描…", { immediate: true });
        case "toggleTeamGroup":
            teamCollapsed = !teamCollapsed;
            window.saveUIPref?.({ teamCollapsed: teamCollapsed ? "1" : "0" });
            return render(true);
        case "toggleTheme":
            themeMode = themeMode === "dark" ? "light" : "dark";
            document.documentElement.dataset.theme = themeMode;
            try { localStorage.setItem("skilldock.themeMode", themeMode); } catch {}
            window.saveUIPref?.({ theme: themeMode });
            return render(true);
        case "page": return go(value, value === "health" ? "conflicts" : "all");
        case "tab": return go(page, value);
        case "stat":
            if (["agents", "mcp", "locks", "groups", "budget", "tests", "team", "audit"].includes(value)) return go(value);
            if (value === "health") return go("health", "conflicts");
            return go("library", value);
        case "view":
            layout = value;
            window.saveUIPref?.({ layout });
            renderToolbar();
            return renderPanel(true);
        case "sort": reversed = !reversed; return renderPanel(true);
        case "toggleBatch":
            batchMode = !batchMode;
            if (!batchMode) selectedSkills.clear();
            renderToolbar();
            renderPanel(true);
            return renderBatchBar();
        case "clearBatch":
            selectedSkills.clear();
            renderPanel(true);
            return renderBatchBar();
        case "toggleSelectSkill":
            if (selectedSkills.has(value)) selectedSkills.delete(value);
            else selectedSkills.add(value);
            renderPanel(true);
            return renderBatchBar();
        case "toggleSelectAll": {
            const q = query.trim().toLowerCase();
            const vis = scan.skills.filter(s => {
                if (at(page) && !s.entries.some(e => e.root === page)) return false;
                if (tab === "shared" && !shared(s)) return false;
                if (tab === "duplicates" && s.sources < 2) return false;
                if (tab === "fixable" && !s.entries.some(e => e.fixable)) return false;
                return (s.name + " " + paths(s)).toLowerCase().includes(q);
            });
            const allSel = vis.length > 0 && vis.every(s => selectedSkills.has(s.name));
            if (allSel) vis.forEach(s => selectedSkills.delete(s.name));
            else vis.forEach(s => selectedSkills.add(s.name));
            renderPanel(true);
            return renderBatchBar();
        }
        case "lang":
            langMode = value === "pro" ? "pro" : "plain";
            try { localStorage.setItem("skilldock.langMode", langMode); } catch {}
            window.saveUIPref?.({ langMode });
            render(true);
            if ($("#dialog").open && typeof reopenDialogForLang === "function") reopenDialogForLang();
            notice(L("已切换为「白话版」", "已切换为「专业版」"));
            return;
        default: return handleDialog(action, value, element);
    }
}
document.addEventListener("click", event => {
    const cmdBtn = event.target.closest("#cmdList .cmd-item");
    if (cmdBtn) {
        const idx = Number(cmdBtn.dataset.cmdIdx);
        if (cmdItems[idx]) executeCmd(cmdItems[idx]);
        return;
    }
    if (!event.target.closest("#scopeMenu") && !event.target.closest(".scope")) {
        closeScopeMenu();
    }
    const element = event.target.closest("button[data-do]");
    if (element && !busy) handle(element.dataset.do, element.dataset.value, element);
});
$("#cmdPalette")?.addEventListener("click", e => {
    const dlg = $("#cmdPalette");
    const r = dlg.getBoundingClientRect();
    if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dlg.close();
});
document.addEventListener("input", event => {
    if (event.target.id === "query") { query = event.target.value; renderPanel(); }
});
window.addEventListener("keydown", e => {
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        openCmdPalette();
        return;
    }
    if (e.key === "Escape" && !$("#dialog").open && !$("#cmdPalette")?.open) {
        if (!$("#scopeMenu")?.hidden) { closeScopeMenu(); return; }
        if (query) {
            query = "";
            $("#query").value = "";
            renderPanel();
        }
    }
});
task(() => load(), "正在扫描本机目录…", { immediate: true });
