"use strict";

const $ = selector => document.querySelector(selector);
const esc = value => String(value ?? "").replace(/[&<>"']/g, c =>
    ({"&":"&amp;", "<":"&lt;", ">":"&gt;", '"':"&quot;", "'":"&#39;"})[c]);
const rpc = (op, params = {}) => window.webkit.messageHandlers.dock.postMessage({ op, ...params });
const command = (action, value = "") => `data-do="${action}" data-value="${esc(value)}"`;
const button = (text, action, value = "", style = "", symbol = "") =>
    `<button class="btn ${style}" ${command(action, value)}>${symbol ? icon(symbol, 15) : ""}${esc(text)}</button>`;
const tool = (symbol, label, action, value = "", style = "") =>
    `<button class="tool ${style}" aria-label="${esc(label)}" title="${esc(label)}" ${command(action, value)}>${icon(symbol, 15)}</button>`;
const titles = { library: "技能库", matrix: "兼容矩阵", health: "健康检查", history: "操作记录", agents: "Agent 接入" };
const actions = { link: "共享链接", copy: "独立安装", sync: "同步副本", disable: "停用入口", unlink: "解除链接", restore: "恢复变更" };
const stateNames = { applied: "已完成", restored: "已恢复", pending: "待恢复", restoring: "待恢复", failed: "失败" };
let data, scan, records, busy = false, noticeTimer;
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
const statusIcon = skill => {
    const text = status(skill);
    return badge(text, ({ "正常": "green", "异常": "red", "同名异版": "purple" })[text] || "amber");
};
const rootIconKey = root => !root ? "folder" : (root.project ? "folder" : (root.key === "shared" ? "shared" : root.agent));
const rootLabel = root => root.key === "codex" ? "Codex" : root.title;
const paths = skill => skill.entries.map(e => e.path).join("\n");

function notice(message) {
    clearTimeout(noticeTimer);
    $("#toast").textContent = message;
    $("#toast").classList.add("on");
    noticeTimer = setTimeout(() => $("#toast").classList.remove("on"), 2600);
}

async function load(op = "scan") {
    data = await rpc(op);
    scan = data.inventory;
    records = data.records;
    if (!titles[page] && !at(page)) page = "library";
    render();
}

async function task(fn, text = "正在读取…") {
    if (busy) return;
    busy = true;
    const timer = setTimeout(() => {
        $("#busy").textContent = text;
        $("#busy").hidden = false;
    }, 220);
    try { await fn(); }
    catch (error) {
        const message = error.message || String(error);
        if ($("#dialog").open) errorMessage(message);
        else if (!scan) $("#panel").innerHTML = empty("扫描失败", message) + button("重新扫描", "scan");
        else showDialog("操作未完成", `<p class="message error">${esc(message)}</p>`, button("知道了", "close"));
    } finally {
        busy = false;
        clearTimeout(timer);
        $("#busy").hidden = true;
    }
}

const sideButton = (key, symbol, name, count = "") => `
<button ${command("page", key)} class="nav ${page === key ? "current" : ""}" title="${esc(name)}">
    ${icon(symbol, 16)}<span>${esc(name)}</span>${count !== "" ? `<b>${count}</b>` : ""}
</button>`;

function render() {
    const n = scan.skills.length;
    const count = scan.skills.reduce((sum, s) => sum + s.entries.length, 0);
    const issues = scan.skills.filter(s => s.issues.length).length;
    const shares = scan.skills.filter(shared).length;
    const agentCount = scan.agents.length;
    const folder = at(page);
    const section = folder ? folder.title : titles[page];
    const project = scan.project?.split("/").at(-1);

    $("#side").innerHTML = `
        <div class="brand">${logo}<span class="brand-sub">DOCK</span></div>
        <nav>
          ${sideButton("library", "grid", "技能库")}
          ${sideButton("matrix", "matrix", "兼容矩阵")}
          ${sideButton("health", "health", "健康检查", issues || "")}
          ${sideButton("history", "history", "操作记录")}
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

    $("header").innerHTML = `<h1>${esc(section)}</h1>
        <button class="scope" ${command("scope")} title="选择项目扫描范围">${esc(project || "本机")} ${icon("down", 12)}</button>
        <div class="space"></div>
        ${page === "agents" ? button("添加自定义 Agent", "addAgent", "", "blue", "plus") :
          `${button("重新扫描", "scan", "", "", "scan")}${button("导入 Skill", "import", "", "blue", "plus")}`}`;

    const stats = [
        ["技能总数", n, "all", false],
        ["安装入口", count, "agents", false],
        ["同源共享", shares, "shared", false],
        ["待检查", issues, "health", issues > 0],
        ["已接 Agent", agentCount, "agents", true]
    ];
    $("#summary").innerHTML = page === "library" ? `<div class="panorama"><canvas aria-hidden="true"></canvas>
        <div class="counts">${stats.map(([label, num, key, accent]) => `<button class="${accent ? "accent" : ""}" ${command("stat", key)}>
        <span>${label}</span>${typePixel(num, 3.6, accent ? "#0044FF" : "#0D2052")}</button>`).join("")}</div></div>` : "";
    if ($(".panorama canvas")) landscape($(".panorama canvas"));
    renderToolbar();
    renderPanel();
}

window.addEventListener("resize", () => {
    if ($(".panorama canvas")) landscape($(".panorama canvas"));
});

function renderToolbar() {
    const root = at(page);
    const tabs = page === "library" ? [["all", "全部"], ["shared", "同源共享"], ["duplicates", "同名多份"], ["disabled", "已停用"]] :
        page === "health" ? [["all", "全部问题"], ["error", "异常"], ["notice", "提醒"]] :
        page === "matrix" ? [["all", "全部"], ["allAgents", "全部已覆盖"], ["missing", "部分缺失"]] : [];
    const filters = tabs.map(([key, name]) => `<button ${command("tab", key)} class="tab ${tab === key ? "active" : ""}">${name}</button>`).join("");
    const caption = root ? `<div class="folderTitle" title="${esc(root.path)}">${esc(short(root.path))}</div>
        ${root.status === "已扫描" ? tool("folder", "在访达中显示", "reveal", root.path) : badge(root.status)}` :
        page === "history" ? `<span class="muted">${records.length} 条本机变更</span>` : "";
    const views = (page === "library" && tab !== "disabled") || root;
    $("#toolbar").innerHTML = page === "agents" ? "" : `<div class="tools">
        ${filters}${caption}<div class="space"></div>
        <label class="search">${icon("search", 15)}<input type="search" aria-label="搜索" id="query"
          placeholder="搜索${page === "history" ? "记录" : " Skill"}" value="${esc(query)}" autocomplete="off"><kbd>⌘ K</kbd></label>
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
        return `<div class="cards">${list.map(s => `
            <button class="skillCard" ${command("detail", s.name)}>
            ${skillName(s)}<div class="excerpt">${esc(s.entries[0].description || s.issues[0]?.detail)}</div>
            <div class="flex">${statusIcon(s)}<div class="space"></div>${s.entries.length} 个入口</div>
            </button>`).join("")}</div>`;
    }
    return table("library", [nameColumn, "安装位置", "入口数", "检查结果", ""], list.map(s => `
        <button class="row item" ${command("detail", s.name)}>
            ${skillName(s)}<span class="roots">${locationNames(s)}</span>
            <span class="number" title="${esc(paths(s))}">${s.entries.length}</span>
            <span>${statusIcon(s)}</span>${icon("arrow", 15)}
        </button>`).join(""));
}

function matrix(list, nameColumn) {
    const stateColor = { "静态通过": "green", "共享候选": "", "无入口": "muted", "检查异常": "red", "多份来源": "purple" };
    const activeAgents = scan.agents;
    const cols = `minmax(180px,220px) repeat(${activeAgents.length}, minmax(94px, 1fr)) 76px`;
    const headers = [
        nameColumn,
        ...activeAgents.map(a => `${icon(a.key, 15)} ${esc(a.shortTitle || a.title)}`),
        "加载/执行"
    ];
    const rows = list.map(s => `
        <div class="row item">
            <button class="sticky-col" ${command("detail", s.name)}>${skillName(s)}</button>
            ${activeAgents.map(a => {
                const result = s.checks[a.key] || { status: "无入口" };
                return `<button class="cell" ${command("evidence", s.name)} data-agent="${esc(a.key)}">
                    ${badge(result.status, stateColor[result.status] ?? "amber")}</button>`;
            }).join("")}
            <button class="muted" ${command("evidence", s.name)}>待验证</button>
        </div>`).join("");
    return `<div class="matrix-wrap">${table("matrix", headers, rows, `--matrix-cols:${cols}`)}</div>`;
}

function health(list, nameColumn) {
    return table("health", [nameColumn, "检查发现", "优先级", ""], list.map(s => `
        <button class="row item" ${command("issues", s.name)}>
            ${skillName(s)}
            <span class="reason">${esc([...new Set(s.issues.map(i => i.kind))].join("、"))}</span>
            <span>${s.issues.some(i => i.blocking) ? badge("异常", "red") : badge("提醒", "amber")}</span>
            ${icon("arrow", 15)}
        </button>`).join(""));
}

function historyList(stopped, matches) {
    const list = (stopped ? disabled() : records).filter(r => matches(r.plan.name, r.plan.destination, r.id));
    if (!list.length) return empty(query ? "没有匹配的记录" : stopped ? "没有已停用的入口" : "暂无操作记录",
        query ? "试试其他关键词" : "分发、停用和恢复操作会记录在这里。");
    return `<div class="records">${list.map(r => {
        const p = r.plan;
        return `<article class="record">
            <div>${skillArt(p.name)}</div>
            <button ${command("record", r.id)} class="recordInfo">
              <strong>${esc(p.name)}</strong> · ${actions[p.request.action]} · ${esc(at(p.location)?.title || p.location)}
              <span>${esc(short(p.destination))}</span>
              <small>${new Date(r.date).toLocaleString("zh-CN", { hour12: false })}　${esc(r.message)}</small>
            </button>
            ${badge(stateNames[r.state], r.state === "failed" ? "red" : "")}
            ${["applied", "pending", "restoring"].includes(r.state) ?
                button(stopped ? "重新启用" : "恢复", "restore", r.id) : button("查看", "record", r.id)}
        </article>`;
    }).join("")}</div>`;
}

function agents() {
    const catalog = scan.catalog || scan.agents;
    const active = catalog.filter(a => a.enabled);
    const inactive = catalog.filter(a => !a.enabled);
    const detectedHidden = inactive.filter(a => a.detected);
    const cnPresets = inactive.filter(a => !a.detected && a.region === "cn");
    const globalPresets = inactive.filter(a => !a.detected && a.region !== "cn");
    const canHide = a => a.builtin && !["codex", "claude"].includes(a.key);

    return `
        <div class="sectionHead">
            <h2>已接入 Agent（${active.length}）</h2>
            <span class="muted">自动检测本机目录与命令，并支持自定义添加任意厂家</span>
        </div>
        <div class="agentCards">${active.map(a => `<article>
            <div class="flex" style="width:100%">
                ${icon(a.key, 20)}<strong>${esc(a.title)}</strong>
                ${a.region === "cn" ? badge("国内", "") : ""}
                <div class="space"></div>
                ${!a.builtin ? badge("自定义", "navy") : (a.detected ? badge("自动检测", "green") : badge("手动启用", ""))}
            </div>
            <div class="label">Skills 目录</div>${fileLine(a.userPath)}
            ${a.projectPath ? `<div class="label">项目级相对路径</div><code class="muted">${esc(a.projectPath)}</code>` : ""}
            <div class="label">命令 / 配置</div>
            <div class="muted" style="font-size:12px">${a.executable ? esc(short(a.executable)) : "未在 PATH 中找到"} · ${a.config ? esc(short(a.config)) : "无配置"}</div>
            <div class="agentFoot">
                ${a.supportsShared ? badge("支持 .agents 共享", "") : badge("独立目录", "muted")}
                <div class="space"></div>
                ${!a.builtin ? `${tool("edit", "编辑", "editAgent", a.key)}${tool("trash", "移除", "removeAgent", a.key)}` :
                  (canHide(a) ? button("隐藏", "hideAgent", a.key, "flat") : "")}
            </div>
        </article>`).join("")}</div>

        ${detectedHidden.length ? `
        <div class="sectionHead"><h3>本机已检测到但暂未启用（${detectedHidden.length}）</h3></div>
        <div class="presetGrid">${detectedHidden.map(a => `<div class="presetCard">
            ${icon(a.key, 18)}
            <div class="presetInfo"><strong>${esc(a.title)}</strong><small>${esc(short(a.userPath))}</small></div>
            ${button("启用", "enableAgent", a.key, "sm blue")}
        </div>`).join("")}</div>` : ""}

        ${cnPresets.length ? `
        <div class="sectionHead"><h3>国内厂家预设（${cnPresets.length}）</h3><span class="muted">含 WorkBuddy、DeepSeek、Trae CN、Qoder、通义灵码、文心快码、Kimi、智谱等</span></div>
        <div class="presetGrid">${cnPresets.map(a => `<div class="presetCard">
            ${icon(a.key, 18)}
            <div class="presetInfo"><strong>${esc(a.title)}</strong><small>${esc(short(a.userPath))}</small></div>
            ${button("接入", "enableAgent", a.key, "sm")}
        </div>`).join("")}</div>` : ""}

        ${globalPresets.length ? `
        <div class="sectionHead"><h3>国际厂家预设（${globalPresets.length}）</h3><span class="muted">点击“接入”即可纳入扫描和分发目标</span></div>
        <div class="presetGrid">${globalPresets.map(a => `<div class="presetCard">
            ${icon(a.key, 18)}
            <div class="presetInfo"><strong>${esc(a.title)}</strong><small>${esc(short(a.userPath))}</small></div>
            ${button("接入", "enableAgent", a.key, "sm")}
        </div>`).join("")}</div>` : ""}

        <div class="sectionHead"><h2>当前扫描目录（${scan.locations.length}）</h2></div>
        <div class="records">${scan.locations.map(r => `<article class="record">
            ${icon(rootIconKey(r), 18)}
            <button class="recordInfo" ${command("page", r.key)}><strong>${esc(r.title)}</strong>
            <span>${esc(short(r.path))}</span>${r.issue ? `<small>${esc(r.issue)}</small>` : ""}</button>
            ${badge(r.status, r.issue ? "red" : (r.status === "已扫描" ? "green" : "muted"))}
            ${r.status === "已扫描" ? tool("folder", "访达中显示", "reveal", r.path) : ""}
        </article>`).join("")}</div>
        <p class="about">SKILLDOCK 1.1.0 · AUTO-DETECT + CUSTOM MULTI-AGENT REGISTRY</p>`;
}

function renderPanel() {
    const panel = $("#panel");
    const q = query.trim().toLowerCase();
    const matches = (...values) => values.join(" ").toLowerCase().includes(q);
    let contents;
    if (page === "agents") contents = agents();
    else if (page === "history" || tab === "disabled") contents = historyList(tab === "disabled", matches);
    else {
        const list = scan.skills.filter(s => {
            if (at(page) && !s.entries.some(e => e.root === page)) return false;
            if (page === "health" && !s.issues.length) return false;
            if (tab === "shared" && !shared(s)) return false;
            if (tab === "duplicates" && s.sources < 2) return false;
            if (tab === "error" && !s.issues.some(i => i.blocking)) return false;
            if (tab === "notice" && s.issues.some(i => i.blocking)) return false;
            const covered = scan.agents.every(a => (s.checks[a.key]?.evidence?.length || 0) > 0);
            if ((tab === "allAgents" && !covered) || (tab === "missing" && covered)) return false;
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
    panel.scrollTop = 0;
}

function go(key, filter = "all") {
    page = key;
    tab = filter;
    query = "";
    render();
}
window.menuCommand = code => {
    if (!scan || $("#dialog").open) return;
    if (code === 4) {
        if (!$("#query")) go("library");
        $("#query")?.focus();
        $("#query")?.select();
    } else if (code === 1) handle("import");
    else if (code === 2) handle("project");
    else if (code === 3) handle("scan");
};
function handle(action, value = "", element) {
    switch (action) {
        case "scan":
            return task(async () => { await load(); notice("扫描完成 · " + scan.skills.length + " 个 Skill · " + scan.agents.length + " 个 Agent"); }, "正在重新扫描…");
        case "page": return go(value);
        case "tab": return go(page, value);
        case "stat": return ["agents", "health"].includes(value) ? go(value) : go("library", value);
        case "view":
            layout = value;
            renderToolbar();
            return renderPanel();
        case "sort": reversed = !reversed; return renderPanel();
        default: return handleDialog(action, value, element);
    }
}
document.addEventListener("click", event => {
    const element = event.target.closest("button[data-do]");
    if (element && !busy) handle(element.dataset.do, element.dataset.value, element);
});
document.addEventListener("input", event => {
    if (event.target.id === "query") { query = event.target.value; renderPanel(); }
});
window.addEventListener("keydown", e => {
    if (e.key === "Escape" && !$("#dialog").open && query) {
        query = "";
        $("#query").value = "";
        renderPanel();
    }
});
task(() => load(), "正在扫描…");
