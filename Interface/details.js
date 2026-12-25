"use strict";

const dialog = $("#dialog");
let selected, form, preview, groupPreview, mcpSyncPreview, editingSuite, errorBack;
const titleFor = entry => at(entry.root)?.title || "外部目录";
let lastDialogReopen = null;
function reopenDialogForLang() {
    if (typeof lastDialogReopen === "function") lastDialogReopen();
}
const fileLine = path => `<div class="file"><code>${esc(short(path))}</code>
    ${tool("copy","复制完整路径","copyText",path)}${tool("edit","用默认编辑器打开","openFile",path)}${tool("folder","在访达中显示","reveal",path)}</div>`;
let pendingConfirm = null;
let pendingConfirmText = "正在执行操作…";
function confirmAction(title, desc, confirmText, onConfirm, busyText = "正在执行操作…") {
    pendingConfirm = onConfirm;
    pendingConfirmText = busyText;
    showDialog(title, `<p>${desc}</p>${note("此操作可在确认后执行，请核对影响范围。")}`,
        footer(button(confirmText, "doConfirmAction", "", "danger")));
}
function renderSimpleMarkdown(raw) {
    let text = String(raw ?? "").replace(/\r\n/g, "\n");
    let fmHtml = "";
    const fmMatch = text.match(/^---\n([\s\S]*?)\n---\n?/);
    if (fmMatch) {
        fmHtml = `<div class="md-fm">${esc(fmMatch[1])}</div>`;
        text = text.slice(fmMatch[0].length);
    }
    const inline = s => esc(s)
        .replace(/`([^`]+)`/g, "<code>$1</code>")
        .replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
    const lines = text.split("\n");
    let out = fmHtml;
    let inCode = false, codeBuf = [], inList = false;
    const flushList = () => { if (inList) { out += "</ul>"; inList = false; } };
    for (const line of lines) {
        if (line.trim().startsWith("```")) {
            flushList();
            if (!inCode) { inCode = true; codeBuf = []; }
            else { out += `<pre><code>${esc(codeBuf.join("\n"))}</code></pre>`; inCode = false; }
            continue;
        }
        if (inCode) { codeBuf.push(line); continue; }
        const h = line.match(/^(#{1,3})\s+(.+)$/);
        if (h) { flushList(); out += `<h${h[1].length}>${inline(h[2])}</h${h[1].length}>`; continue; }
        const li = line.match(/^\s*[-*]\s+(.+)$/);
        if (li) { if (!inList) { out += "<ul>"; inList = true; } out += `<li>${inline(li[1])}</li>`; continue; }
        if (!line.trim()) { flushList(); continue; }
        flushList();
        out += `<p>${inline(line)}</p>`;
    }
    flushList();
    if (inCode) out += `<pre><code>${esc(codeBuf.join("\n"))}</code></pre>`;
    return `<div class="md-view">${out}</div>`;
}
let mdViewState = { path: "", raw: "", mode: "rendered" };
function showMarkdownDialog() {
    const body = mdViewState.mode === "raw"
        ? `<pre>${esc(mdViewState.raw)}</pre>`
        : renderSimpleMarkdown(mdViewState.raw);
    const toggleBtn = button(mdViewState.mode === "raw" ? "排版预览" : "查看源码", "toggleMdMode", "", "flat");
    const editBtn = button("用默认编辑器打开", "openFile", mdViewState.path, "", "edit");
    showDialog(selected.name + " · SKILL.md", body,
        button("返回来源", "section", "source") + toggleBtn + editBtn, true);
}
const note = text => `<p class="message">${esc(text)}</p>`;
const footer = html => button("取消","close","","flat")+html;
function showDialog(title, html, buttons="", wide=false) {
    errorBack = null;
    dialog.className = wide?"wide":"";
    dialog.innerHTML = `<div class="dialogHeader"><h2>${esc(title)}</h2>${tool("x","关闭","close")}</div>
        <div class="dialogContent">${html}</div>
        <div class="callout" role="alert" hidden></div>
        ${buttons ? `<div class="dialogFooter">${buttons}</div>`:""}`;
    if (!dialog.open) {
        if (busy && busyEl?.open) busyBehindNewDialog = true;
        dialog.showModal();
    }
    $(".dialogContent").scrollTop = 0;
}
function errorMessage(text) {
    const alert = $(".callout");
    alert.textContent = text;
    alert.hidden = false;
    if (errorBack) errorBack();
}
dialog.addEventListener("click",e=>{
    const r = dialog.getBoundingClientRect();
    if (!busy && (e.clientX < r.left || e.clientY < r.top || e.clientX > r.right || e.clientY > r.bottom)) dialog.close();
});
dialog.addEventListener("cancel", e=>{if (busy) e.preventDefault();});

function openDetails(name, section="source", agent="") {
    lastDialogReopen = () => openDetails(name, section, agent);
    selected = item(name);
    if (!selected) return notice("请重新扫描入口");
    const s = selected;
    const top = `<div class="detailNav">${[
        ["source","安装来源"],
        ["issues","检查与依赖"],
        ["evidence","兼容性与适配"],
        ["tests","测试验证"],
        ["lock","版本锁定"]
    ].map(([id,text])=>
        `<button class="tab ${section===id?"active":""}" ${command("section",id)}>${text}</button>`).join("")}</div>`;
    let content = "";
    if (section==="source") {
        content = `<div class="flex">${skillArt(name)}<strong>${s.entries.length} 个位置 · ${s.sources} 份原文件</strong>
                ${badge(uiLabel(s.relation),s.sources>1?"purple":"")}${lockBadge(s.lockState || "unlocked")}<div class="space"></div>
                ${s.sources>1?button("对比文件","compare"):""}</div>`;
        const groups = new Map();
        for (const entry of s.entries) {
            if (!groups.has(entry.real)) groups.set(entry.real,[]);
            groups.get(entry.real).push(entry);
        }
        for (const [real, entries] of groups) {
            const first = entries[0];
            const tokDetail = `开头简介 ${first.metadataTokens || 0} · 正文 ${first.bodyTokens || first.estimatedTokens || 0} · 附页 ${first.referencesTokens || 0}`;
            content += `<section class="source">
                <div class="flex"><strong>原文件</strong>
                ${first.version?badge("v"+first.version):""}
                ${first.lineCount?badge(`${first.lineCount} 行 · 约 ${first.totalTokens || first.estimatedTokens} 字量`, first.lineCount > 500 ? "amber" : "muted"):""}
                <code class="muted">${esc(first.digest.slice(0,10))}</code>
                <div class="space"></div>${first.digest?button("查看正文","read",first.path,"flat"):""}</div>
                <small class="muted" style="font-family:'SF Mono',Menlo,monospace">简介 ${first.descriptionChars || first.description?.length || 0} 字 · ${tokDetail}</small>
                ${fileLine(real)}
                ${first.description?`<p class="desc">${esc(first.description)}</p>`:""}
                ${entries.map(e=>`<div class="entry">
                    <div class="flex">${icon(at(e.root).project?"folder":e.root,16)}
                        <strong>${esc(titleFor(e))}</strong>
                        <span class="muted">${e.link?"快捷方式":"文件夹"}</span>
                        <div class="space"></div>
                        ${e.link && !e.digest ? button("重连目标", "relinkEntry", e.path, "sm blue", "sync") : ""}
                        ${e.fixable?button("预览修复","fix",e.path,"sm","wrench"):""}
                        ${e.link?button("取消快捷方式","unlink",e.path,"flat"):""}
                        ${button("停用","disable",e.path,"flat danger")}
                    </div>
                    ${fileLine(e.path)}
                </div>`).join("")}
            </section>`;
        }
    } else if (section==="issues") {
        const primary = s.entries.find(e => e.digest) || s.entries[0];
        const cmds = [...new Set(s.entries.flatMap(e => e.commands || []))];
        const envs = [...new Set(s.entries.flatMap(e => e.envVars || []))];
        const skillDeps = [...new Set(s.entries.flatMap(e => e.skillDeps || []))];
        const mcpDeps = [...new Set(s.entries.flatMap(e => e.mcpDeps || []))];
        const runtimes = primary?.runtimes || [];
        const secFindings = s.entries.flatMap(e => e.securityFindings || []);

        content = `<section class="source">
            <div class="flex"><strong>需要哪些配套条件</strong><div class="space"></div>
            ${primary?.lineCount ? badge(`${primary.lineCount} 行 · 约 ${primary.totalTokens || primary.estimatedTokens} 字量`, primary.estimatedTokens > 5000 ? "amber" : "muted") : ""}</div>
            <div class="depGrid">
                <div><span class="label">电脑工具</span><div class="chipRow">${cmds.length ? cmds.map(c => badge(c, "")).join("") : `<span class="muted">不需要</span>`}</div></div>
                <div><span class="label">外接工具（MCP）</span><div class="chipRow">${mcpDeps.length ? mcpDeps.map(m => badge("MCP: " + m, "purple")).join("") : `<span class="muted">不需要</span>`}</div></div>
                <div><span class="label">要先装的 Skill</span><div class="chipRow">${skillDeps.length ? skillDeps.map(d => badge(d, "navy")).join("") : `<span class="muted">不需要</span>`}</div></div>
                <div><span class="label">电脑环境变量</span><div class="chipRow">${envs.length ? envs.map(v => badge(v, "amber")).join("") : `<span class="muted">不需要</span>`}</div></div>
            </div>
            ${runtimes.length ? `<div class="label" style="margin-top:10px">配套软件版本检查</div><div class="chipRow" style="margin-top:4px">${runtimes.map(r =>
                badge(`${r.runtime} ${r.requirement}（本机 ${r.detectedVersion || "未安装"}）`, r.satisfied ? "green" : "red")).join("")}</div>` : ""}
            ${primary?.frontmatterKeys?.length ? `<div class="label" style="margin-top:10px">已写的开头设置信息</div><div class="chipRow" style="margin-top:4px">${primary.frontmatterKeys.map(k => badge(k, "muted")).join("")}</div>` : ""}
        </section>`;

        const depEnvIssues = s.issues.filter(i => ["缺少命令", "运行环境版本", "缺少环境变量"].includes(i.kind));
        content += `<div class="flex" style="margin-top:14px">${statusIcon(s)}<strong>${s.issues.length} 项文件与安全检查</strong><div class="space"></div>
            ${depEnvIssues.length ? button("复制环境配置命令", "copyEnvCmds", s.name, "sm", "copy") : ""}
            ${s.entries.find(e => e.fixable) ? button("预览自动修复", "fix", s.entries.find(e => e.fixable).path, "sm blue", "wrench") : ""}</div>`;
        if (!s.issues.length && !secFindings.length) content += note("已检查开头设置、内容长度与记忆占用、快捷方式、多层附页、配套软件版本、环境变量及脚本安全。");
        for (const i of s.issues) {
            const paths = s.entries.filter(e=>e.issues.some(x=>x.detail===i.detail)).map(e=>short(e.path));
            const locHint = i.line ? `第 ${i.line} 行${i.snippet ? "：" + i.snippet : ""}` : (i.snippet || "");
            content += `<div class="source"><div class="flex">${badge(uiLabel(i.kind),i.blocking?"red":"amber")}<div class="space"></div>${i.file ? tool("edit", "打开问题文件", "openFile", i.file) : ""}</div>
                <p class="reasonText">${esc(uiText(i.detail))}</p>
                ${locHint ? `<code class="issuePaths" style="margin:4px 0">${esc(locHint)}</code>` : ""}
                <p class="advice">${esc(uiText(i.advice))}</p>
                <code class="issuePaths">${esc(paths.join("\n"))}</code></div>`;
        }
    } else if (section==="evidence") {
        const agents = [...scan.agents].sort((a,b)=>Number(b.key===agent)-Number(a.key===agent));
        const primarySource = distinct()[0];
        content = agents.map(a=>{
            const check = s.checks[a.key] || {status:"无入口", loading:"待验证", execution:"待验证", evidence:[], unsupportedFields:[], missingMCPs:[], reasons:[], adaptable:false};
            const local = s.entries.filter(e=>check.evidence.includes(e.path));
            const cap = a.capabilities || {};
            const targetRoot = scan.locations.find(r => r.agent === a.key && !r.project)?.key || "";
            return `<section class="source">
                <div class="flex">${icon(a.key,18)}<strong>${esc(a.title)}</strong>${badge(uiLabel(check.status), check.status==="静态通过"?"green":(check.status==="缺少 MCP"||check.status==="检查异常"?"red":(check.status==="字段差异"?"amber":"")))}
                ${check.stale ? badge("验证已过期", "amber") : ""}
                <div class="space"></div>
                ${primarySource && targetRoot && (check.adaptable || check.status === "无入口") ?
                    button(check.adaptable ? "生成兼容版" : "兼容安装", "quickAdapt", JSON.stringify({ source: primarySource.path, target: targetRoot }), "sm", "wrench") : ""}
                ${button("验证", "runTests", JSON.stringify({ skillName: s.name, agent: a.key }), "sm flat", "play")}
                <span class="muted">${time(scan.scanned)}</span></div>
                <div class="levels"><span>${L("AI 能否看到", "加载验证")}　${esc(uiLabel(check.loading))}</span><span>${L("复查结果", "回归测试")}　${esc(uiText(check.execution))}</span><span>${L("改完何时生效", "热更新")}　${esc(uiText(cap.hotReload || "-"))}</span></div>
                ${check.unsupportedFields?.length ? `<div class="message warning">该平台不支持或将忽略字段：<code>${esc(check.unsupportedFields.join(", "))}</code></div>` : ""}
                ${check.missingMCPs?.length ? `<div class="message error">
                    <div>缺少必需 MCP 服务：<code>${esc(check.missingMCPs.join(", "))}</code>（请检查 ${esc((cap.mcpConfigPaths || []).join(" / "))}）</div>
                    <div class="actionRow" style="margin-top:8px">${check.missingMCPs.map(dep => {
                        const existing = (scan.mcp?.servers || []).find(m => m.name.toLowerCase() === dep.toLowerCase());
                        if (existing) {
                            const payload = JSON.stringify({ name: existing.name, agent: existing.agent, scope: existing.scope, preselectTarget: a.key });
                            return button(`从 ${existing.agentTitle} 一键同步 ${dep}`, "openMCPSync", payload, "sm blue", "sync");
                        }
                        const payload = JSON.stringify({ name: dep, agent: "", targetAgent: a.key, scope: "user" });
                        return button(`生成 ${dep} 配置片段`, "openMCPSnippet", payload, "sm");
                    }).join("")}</div>
                </div>` : ""}
                ${check.evidence.map(fileLine).join("") || note("这个 AI 的目录里还没找到它。优先顺序：" + uiText(cap.scopePriority || "-"))}
                ${cap.notes ? `<p class="advice" style="margin-top:6px">平台说明：${esc(uiText(cap.notes))}</p>` : ""}
                ${local.map(e=>`<div class="facts">
                    ${e.compatibility?note(uiText(e.compatibility)):""}
                    <p>${esc(titleFor(e))} · ${e.references.length} 个引用 · ${esc(e.commands.join("、") || "未识别到命令依赖")}</p>
                </div>`).join("")}
            </section>`;
        }).join("")+note("判断依据来自本机文件夹、各家 AI 规则库和外接工具连接状态；点「验证」即可检查 AI 能否看到并跑一遍考题。");
    } else if (section==="tests") {
        const suite = (scan.verification?.suites || []).find(x => x.skillName === s.name);
        const runs = (scan.verification?.latestRuns || []).filter(r => r.skillName === s.name);
        const defaultAgent = scan.agents.find(a => s.checks[a.key]?.evidence?.length)?.key || scan.agents[0]?.key || "";
        content = `<section class="source">
            <div class="flex">
                <strong>${L("三层验证与复查测试", "三层验证与回归测试")}</strong>
                ${verificationBadgeForSkill(s)}
                <div class="space"></div>
                ${suite ? button(L("编辑考题", "编辑用例") + " (" + suite.cases.length + ")", "editTestSuite", s.name, "sm") : button(L("一键生成考题", "一键生成用例"), "initTests", s.name, "sm blue", "flask")}
            </div>
            <div class="inputRow" style="margin-top:10px">
                <select id="runTestAgent" style="flex:1;height:32px;border:1px solid var(--line-strong);border-radius:2px;padding:0 8px">
                    ${scan.agents.map(a => `<option value="${esc(a.key)}" ${a.key === defaultAgent ? "selected" : ""}>目标 Agent：${esc(a.title)}</option>`).join("")}
                </select>
                ${button(L("运行验证与复查", "运行验证与回归"), "runSkillTestsWithPicker", s.name, "sm blue", "play")}
            </div>
        </section>`;
        if (runs.length) {
            content += runs.map(r => {
                const isStale = s.checks[r.agent]?.stale;
                return `<section class="source">
                    <div class="flex">
                        ${icon(r.agent, 16)}<strong>${esc(r.agentTitle)}</strong>
                        ${badge("AI：" + uiLabel(r.loadingStatus), r.loadingStatus === "加载通过" ? "green" : (r.loadingStatus === "加载受阻" ? "red" : "amber"))}
                        ${badge(`考题 ${r.passedCount}/${r.caseResults.length}`, r.failedCount === 0 ? "green" : "red")}
                        ${isStale ? badge("内容已变更·已过期", "amber") : ""}
                        <div class="space"></div>
                        ${button("完整报告", "viewTestRun", r.id, "sm flat")}
                    </div>
                    <small class="muted" style="font-family:'SF Mono',Menlo,monospace">${new Date(r.date).toLocaleString("zh-CN", { hour12: false })} · 耗时 ${r.durationMs}ms · 校验码 ${esc(r.skillDigest.slice(0, 10))}</small>
                    ${r.caseResults.map(c => `<div class="caseCard ${c.passed ? "pass" : "fail"}">
                        <div class="flex">
                            ${badge(c.passed ? L("通过", "PASS") : L("未通过", "FAIL"), c.passed ? "green" : "red")}
                            ${badge(caseKindLabel(c.kind), "muted")}
                            <strong>${esc(c.title)}</strong>
                        </div>
                        <p class="advice" style="margin:5px 0 0">${esc(c.detail)}</p>
                    </div>`).join("")}
                </section>`;
            }).join("");
        } else {
            content += note("尚无运行记录。点击上方「一键生成考题」自动创建四类测试题目，再点击「运行验证与复查」。");
        }
    } else {
        const lockItem = (scan.lockfile?.items || []).find(x => x.name === s.name);
        const state = lockItem?.state || s.lockState || "unlocked";
        content = `<section class="source">
            <div class="flex"><strong>版本锁定状态</strong>${lockBadge(state)}<div class="space"></div>
                ${button(state === "locked" ? "更新标准记录" : "锁定当前版本", "lockOne", s.name, "sm blue", "lock")}
                ${state !== "unlocked" ? button("解除锁定", "unlockOne", s.name, "sm flat") : ""}
            </div>
            <p class="reasonText">${esc(uiText(lockItem?.detail || "尚未将该 Skill 加入版本锁。"))}</p>
            ${lockItem?.lockedAt ? `<p class="advice">锁定时间：${new Date(lockItem.lockedAt).toLocaleString("zh-CN", { hour12: false })}</p>` : ""}
            ${lockItem?.lockedDigest ? `<div class="label">锁定 SKILL.md 校验码</div><code>${esc(lockItem.lockedDigest)}</code>` : ""}
            ${lockItem?.currentDigest ? `<div class="label" style="margin-top:8px">当前 SKILL.md 校验码</div><code>${esc(lockItem.currentDigest)}</code>` : ""}
            ${lockItem?.lockedRevision ? `<div class="label" style="margin-top:8px">锁定文件夹校验码</div><code>${esc(lockItem.lockedRevision)}</code>` : ""}
            ${lockItem?.currentRevision ? `<div class="label" style="margin-top:8px">当前文件夹校验码</div><code>${esc(lockItem.currentRevision)}</code>` : ""}
        </section>
        ${note("锁定记录存在本机备份文件夹里，记录整个 Skill 文件夹的校验码；以后只要有人悄悄改过文件，就会提醒「有改动」。")}`;
    }
    showDialog(name,top+content,footer(button("分发 / 适配","distribute","","blue","plus")),true);
}

function openAgentCapabilities(key) {
    lastDialogReopen = () => openAgentCapabilities(key);
    const a = agentByKey(key);
    if (!a) return;
    const cap = a.capabilities || {};
    const agentMCPs = (scan.mcp?.servers || []).filter(m => m.agent === a.key);
    showDialog(L(`平台说明 · ${a.title}`, `能力画像 · ${a.title}`), `
        <section class="source">
            <div class="flex">${icon(a.key, 20)}<strong>${esc(a.title)}</strong><code>${esc(a.key)}</code><div class="space"></div>${a.supportsShared ? badge("支持 .agents 共用", "green") : badge("独立目录", "muted")}</div>
            <p class="reasonText">${esc(uiText(cap.notes || "支持常见 Skill 格式。"))}</p>
            <div class="depGrid" style="margin-top:10px">
                <div><span class="label">${L("外接工具配置格式", "MCP 配置格式")}</span><div style="margin-top:4px">${badge((cap.mcpFormat || "json").toUpperCase(), "")}</div></div>
                <div><span class="label">${L("支持的连接方式", "支持的传输方式")}</span><div class="chipRow" style="margin-top:4px">${(cap.mcpTransports || []).map(t => badge(t, "green")).join("")}</div></div>
                <div><span class="label">${L("简介字数上限", "描述预算上限")}</span><div class="muted" style="margin-top:4px">${(cap.maxDescriptionChars || 16000).toLocaleString()} 字 · 建议不超过 ${cap.recommendedMaxSkills || 25} 个</div></div>
                <div><span class="label">${L("改完何时生效", "热更新机制")}</span><div class="muted" style="margin-top:4px">${esc(uiText(cap.hotReload || "-"))}</div></div>
            </div>
            <div class="label" style="margin-top:12px">${L("优先用哪份", "加载作用域优先级")}</div>
            <p class="advice">${esc(uiText(cap.scopePriority || "-"))}</p>
            <div class="label" style="margin-top:10px">${L("记忆空间与数量提示", "上下文与数量提示")}</div>
            <p class="advice">${esc(uiText(cap.maxSkillHint || "-"))}</p>
            <div class="label" style="margin-top:10px">${L("支持的开头设置项", "支持的 Frontmatter 字段")}（${(cap.supportedFrontmatter || []).length}）</div>
            <div class="chipRow" style="margin-top:5px">${(cap.supportedFrontmatter || []).map(f => badge(f, "muted")).join("")}</div>
            <div class="label" style="margin-top:12px">MCP 配置文件路径</div>
            <code class="issuePaths">${esc([...(cap.mcpConfigPaths || []).map(p => "~/" + p), ...(cap.projectMCPPaths || []).map(p => "<project>/" + p)].join("\n") || "未声明")}</code>
        </section>
        ${agentMCPs.length ? `<div class="sectionHead"><h3>本机已识别 MCP（${agentMCPs.length}）</h3></div>
            <div class="chipRow">${agentMCPs.map(m => badge(`${m.name} (${m.transport})`, m.plaintextSecrets.length ? "red" : "green")).join("")}</div>` : ""}`,
        button("关闭", "close", "", "blue"), true);
}

// MARK: V3.0 Group Editor & Activation Dialogs
function openGroupForm(existing = null) {
    const selectedSet = new Set(existing?.skills || []);
    const scopeVal = existing?.scope || (scan.project ? "project" : "global");
    showDialog(existing?.id ? "编辑任务分组" : "新建任务分组", `
        <input type="hidden" id="groupId" value="${esc(existing?.id || "")}">
        <label class="field">分组名称 *
            <input type="text" id="groupName" value="${esc(existing?.name || "")}" placeholder="例如：前端开发 / 视频课程制作 / 安全审计">
        </label>
        <label class="field">用途说明（选填）
            <input type="text" id="groupDesc" value="${esc(existing?.description || "")}" placeholder="简述该任务场景及启用范围">
        </label>
        <label class="field">生效范围
            <select id="groupScope">
                <option value="global" ${scopeVal === "global" ? "selected" : ""}>全电脑通用</option>
                ${scan.project ? `<option value="project" ${scopeVal === "project" ? "selected" : ""}>仅当前项目（${esc(scan.project.split("/").at(-1))}）</option>` : ""}
            </select>
        </label>
        <div class="field">选择包含的 Skill *（共 ${scan.skills.length} 项）
            <div class="skillChecklist" id="groupSkillList">
                ${scan.skills.map(s => `<label title="${esc(s.entries[0]?.description || s.name)}">
                    <input type="checkbox" name="groupSkill" value="${esc(s.name)}" ${selectedSet.has(s.name) ? "checked" : ""}>
                    <span>${esc(s.name)}</span>
                </label>`).join("")}
            </div>
        </div>`,
        footer(button("保存分组", "saveGroup", "", "blue")), true);
}

function openGroupActivateForm(groupId, preferredAgent = "") {
    const group = (scan.groups || []).find(g => g.id === groupId);
    if (!group) return;
    const roots = scan.locations.map(r => [r.key, `${r.title}　${short(r.path)}`]);
    const agentLoc = preferredAgent ? scan.locations.find(r => r.agent === preferredAgent && !r.project)?.key : "";
    const defaultLoc = agentLoc || scan.locations.find(r => r.project)?.key || scan.locations.find(r => r.key === "claude")?.key || scan.locations[0]?.key || "";
    showDialog(`按需切换分组 · ${group.name}`, `
        <input type="hidden" id="actGroupId" value="${esc(group.id)}">
        ${note(`该分组包含 ${group.skills.length} 个 Skill。预览阶段不会改动任何文件，执行前将自动备份被停用的实体目录。`)}
        <label class="field">目标安装目录
            <select id="actTarget">${options(roots, defaultLoc)}</select>
        </label>
        <div class="field">切换模式
            <div class="modes">
                <label><input type="radio" name="actMode" value="exclusive" checked>
                    <span>${L("只用这一组（推荐）", "独占切换（推荐）")}<small>${L("启用组内全部 Skill，同时暂关该目录里不在组内的 Skill，最大化节省 AI 记忆空间。", "启用组内全部 Skill，同时停用/解链该目录中的组外 Skill，最大化节省上下文预算。")}</small></span></label>
                <label><input type="radio" name="actMode" value="additive">
                    <span>${L("只补缺的", "增量启用")}<small>${L("只补齐组内尚未安装的 Skill，保留目标目录里原有的其他项。", "仅补齐组内尚未安装的 Skill，保留目标目录原有其他项。")}</small></span></label>
            </div>
        </div>
        <label class="checkRow">
            <input type="checkbox" id="actAdapt" checked>
            <span>遇到目标 AI 不支持的开头设置项时，自动生成兼容版副本</span>
        </label>`,
        footer(button("预览切换影响", "previewGroupActivation", "", "blue")));
}

function showGroupActivationPreview(wrap) {
    groupPreview = wrap;
    const p = wrap.plan;
    const charDelta = p.afterDescriptionChars - p.beforeDescriptionChars;
    const tokDelta = p.afterTotalTokens - p.beforeTotalTokens;
    const fmtDelta = n => n === 0 ? "0" : (n > 0 ? "+" + n.toLocaleString() : n.toLocaleString());
    showDialog(`切换预览 · ${p.groupName}`, `
        <div class="flex">${badge(p.locationTitle, "")}${badge(p.request.mode === "exclusive" ? "只用这一组" : "只补缺的", "purple")}${badge(p.steps.length + " 步一步到位修改", "navy")}</div>
        <div class="deltaGrid">
            <div class="deltaBox"><span class="label">Skill 数量</span><strong>${p.beforeCount} → ${p.afterCount}</strong></div>
            <div class="deltaBox"><span class="label">简介字数变化</span><strong>${p.beforeDescriptionChars.toLocaleString()} → ${p.afterDescriptionChars.toLocaleString()} (${fmtDelta(charDelta)})</strong></div>
            <div class="deltaBox"><span class="label">估算记忆占用变化</span><strong>${p.beforeTotalTokens.toLocaleString()} → ${p.afterTotalTokens.toLocaleString()} (${fmtDelta(tokDelta)})</strong></div>
        </div>
        ${p.warnings.length ? `<div class="message warning">${esc(uiText(p.warnings.join("\n")))}</div>` : ""}
        ${p.steps.length ? `<div class="sectionHead"><h3>待执行步骤（${p.steps.length}）</h3></div>
            <div class="records">${p.steps.map(st => `<div class="record" style="padding:9px 12px">
                ${badge(actionLabel(st.request.action), ["disable", "unlink"].includes(st.request.action) ? "amber" : "green")}
                <div class="recordInfo"><strong>${esc(st.name)}</strong><span>${esc(short(st.destination))}</span></div>
            </div>`).join("")}</div>` : note("目标目录已经完全符合该分组要求，无需变更。")}
        ${p.skipped.length ? `<p class="advice" style="margin-top:8px">已跳过（无需重复操作）：${esc(p.skipped.join("、"))}</p>` : ""}`,
        footer(p.steps.length ? button("确认执行切换", "applyGroupActivation", "", "blue") : ""), true);
}

// MARK: V3.0 MCP Redacted Sync & Snippet Dialogs
let snippetContext = null;
async function openMCPSnippetDialog(payload, overrideTarget = "") {
    const info = typeof payload === "string" ? JSON.parse(payload) : payload;
    const eligible = (scan.catalog || scan.agents).filter(a => (a.capabilities?.mcpConfigPaths?.length || 0) > 0);
    const chosenTarget = overrideTarget || info.targetAgent || eligible.find(a => a.key !== info.agent && a.enabled)?.key || eligible[0]?.key || "codex";
    snippetContext = { ...info, targetAgent: chosenTarget };
    const snip = await rpc("mcpSnippet", {
        serverName: info.name,
        sourceAgent: info.agent || "",
        targetAgent: chosenTarget,
        scope: info.scope || "user"
    });
    const syncPayload = info.agent ? JSON.stringify({ name: info.name, agent: info.agent, scope: info.scope || "user", preselectTarget: chosenTarget }) : "";
    showDialog(`MCP 安全配置片段 · ${snip.serverName}`, `
        <label class="field">目标 Agent 格式
            <select id="snippetTargetAgent">
                ${eligible.map(a => `<option value="${esc(a.key)}" ${a.key === chosenTarget ? "selected" : ""}>${esc(a.title)}（${esc((a.capabilities?.mcpFormat || "json").toUpperCase())}）</option>`).join("")}
            </select>
        </label>
        ${note(uiText(snip.note))}
        ${snip.redactedSecrets.length ? `<div class="message warning">已自动隐去明文密码，换成安全代号：${esc(snip.redactedSecrets.join("、"))}</div>` : ""}
        <div class="label">目标配置文件路径</div>
        ${fileLine(snip.targetPath)}
        <div class="label" style="margin-top:10px">可直接复制的 ${esc(snip.targetFormat.toUpperCase())} 片段</div>
        <pre class="snippetPre">${esc(snip.snippet)}</pre>`,
        footer(
            button("复制片段", "copyText", snip.snippet, "", "copy") +
            (syncPayload && chosenTarget !== info.agent ? button("直接安全写入同步", "openMCPSync", syncPayload, "blue", "sync") : "")
        ), true);
}

function openMCPSyncForm(payload) {
    const info = JSON.parse(payload);
    const eligible = (scan.catalog || scan.agents).filter(a =>
        (a.capabilities?.mcpConfigPaths?.length || 0) > 0 && a.key !== info.agent
    );
    showDialog(`${L("MCP 安全同步", "MCP 脱敏同步")} · ${info.name}`, `
        <input type="hidden" id="syncServer" value="${esc(info.name)}">
        <input type="hidden" id="syncSourceAgent" value="${esc(info.agent)}">
        <input type="hidden" id="syncSourceScope" value="${esc(info.scope)}">
        ${note(`来源：${agentByKey(info.agent)?.title || info.agent}（${info.scope === "project" ? "仅当前项目" : "全电脑通用"}）。同步前会自动把写死的密码换成安全代号，绝不会直接把密码抄过去。`)}
        <div class="field">选择要同步到的 AI（可多选，会自动转换成对应格式）
            <div class="targetGrid">
                ${eligible.map(a => {
                    const checked = info.preselectTarget ? (a.key === info.preselectTarget) : a.enabled;
                    return `<label>
                    <input type="checkbox" name="syncTarget" value="${esc(a.key)}" ${checked ? "checked" : ""}>
                    <span>${esc(a.title)} <small class="muted">(${esc((a.capabilities?.mcpFormat || "json").toUpperCase())})</small></span>
                </label>`;
                }).join("")}
            </div>
        </div>
        <label class="field">同步到哪个位置
            <select id="syncTargetScope">
                <option value="user" ${info.scope === "user" ? "selected" : ""}>全电脑通用设置（推荐）</option>
                ${scan.project ? `<option value="project" ${info.scope === "project" ? "selected" : ""}>仅当前项目（${esc(scan.project.split("/").at(-1))}）</option>` : ""}
            </select>
        </label>
        <label class="checkRow">
            <input type="checkbox" id="syncOverwrite" checked>
            <span>目标已存在同名 MCP 时允许更新（仅替换该服务项，完整保留其他配置与注释）</span>
        </label>`,
        footer(button("生成安全同步预览", "previewMCPSync", "", "blue")), true);
}

function showMCPSyncPreview(wrap) {
    mcpSyncPreview = wrap;
    const p = wrap.plan;
    showDialog(`MCP 同步预览 · ${p.canonical.name}`, `
        <div class="flex">${badge(p.canonical.transport, "")}${badge(`目标 ${p.targets.length} 个 Agent`, "navy")}${p.redactedSecrets.length ? badge(`已自动隐去 ${p.redactedSecrets.length} 处密码`, "amber") : badge("不含明文密码", "green")}</div>
        ${p.warnings.length ? `<div class="message warning">${esc(uiText(p.warnings.join("\n")))}</div>` : ""}
        ${p.targets.map(t => `<section class="source">
            <div class="flex">
                ${icon(t.targetAgent, 18)}<strong>${esc(t.targetAgentTitle)}</strong>
                ${badge(t.targetFormat.toUpperCase(), "muted")}
                ${badge(t.existedBefore ? "只改这一项" : "新建文件", t.existedBefore ? "" : "purple")}
                ${!t.transportCompatible ? badge("连接方式不支持", "red") : badge("连接方式兼容", "green")}
                <div class="space"></div>
                <span class="muted" style="font-size:11.5px">何时生效：${esc(uiText(t.hotReloadHint))}</span>
            </div>
            ${fileLine(t.targetPath)}
            <p class="advice" style="margin:4px 0">${esc(uiText(t.preservedKeysNote))}</p>
            ${t.warnings.length ? `<div class="message warning">${esc(uiText(t.warnings.join("\n")))}</div>` : ""}
            <pre class="snippetPre">${esc(t.renderedSnippet)}</pre>
        </section>`).join("")}
        ${note("确认后将为每个目标 Agent 单独保存原文件自动备份，写完自动复查格式并确认不含明文密码；随时可在「同步与撤回」按 Agent 单独还原。")}`,
        footer(button("确认写入并复检", "applyMCPSync", "", "blue")), true);
}

// MARK: V3.0 Test Suite Editor & Run Report Dialogs
function openTestSuiteEditor(skillName) {
    const existing = (scan.verification?.suites || []).find(s => s.skillName === skillName);
    editingSuite = existing ? JSON.parse(JSON.stringify(existing)) : {
        skillName,
        updatedAt: new Date().toISOString(),
        cases: [{
            id: crypto.randomUUID ? crypto.randomUUID() : String(Date.now()),
            title: "该启动时能启动",
            kind: "trigger_positive",
            prompt: "",
            expectedTrigger: true,
            competitorSkill: null,
            command: null,
            expectContains: [],
            expectNotContains: [],
            timeoutSeconds: 15
        }]
    };
    renderTestSuiteEditor();
}

function renderTestSuiteEditor() {
    const s = editingSuite;
    const rows = s.cases.map((c, idx) => `<div class="caseEditorRow" data-idx="${idx}">
        <div class="flex" style="margin-bottom:8px">
            <strong>考题 #${idx + 1}</strong>
            <select class="caseKind" data-idx="${idx}" style="height:28px;border:1px solid var(--line-strong);border-radius:2px;padding:0 6px;font-size:12px">
                <option value="trigger_positive" ${c.kind === "trigger_positive" ? "selected" : ""}>该启动时能启动（应该选中）</option>
                <option value="trigger_negative" ${c.kind === "trigger_negative" ? "selected" : ""}>不该启动时不乱动（不要误选）</option>
                <option value="trigger_boundary" ${c.kind === "trigger_boundary" ? "selected" : ""}>相似提问选对它（胜过易混淆技能）</option>
                <option value="execution" ${c.kind === "execution" ? "selected" : ""}>实际运行检查（独立沙盘）</option>
            </select>
            <div class="space"></div>
            ${s.cases.length > 1 ? button("删除", "removeEditorCase", String(idx), "sm flat danger") : ""}
        </div>
        <label class="field">考题标题
            <input type="text" class="caseTitle" data-idx="${idx}" value="${esc(c.title)}">
        </label>
        ${c.kind === "execution" ? `
            <label class="field">自动检查命令（会在独立沙盘运行，不碰真文件）
                <textarea class="caseCommand" data-idx="${idx}">${esc(c.command || "")}</textarea>
            </label>
            <label class="field">输出必须包含（逗号分隔，选填）
                <input type="text" class="caseExpect" data-idx="${idx}" value="${esc((c.expectContains || []).join(", "))}">
            </label>` : `
            <label class="field">测试提示词（模拟用户输入）
                <textarea class="casePrompt" data-idx="${idx}">${esc(c.prompt || "")}</textarea>
            </label>
            ${c.kind === "trigger_boundary" ? `<label class="field">竞争对手 Skill 名称
                <input type="text" class="caseRival" data-idx="${idx}" value="${esc(c.competitorSkill || "")}" placeholder="填写容易混淆的另一个 Skill 名称">
            </label>` : ""}`}
    </div>`).join("");

    showDialog(`编辑考题组 · ${s.skillName}`, `
        ${rows}
        <div class="flex" style="margin-top:8px">
            ${button("添加：能启动", "addEditorCase", "trigger_positive", "sm")}
            ${button("添加：不乱动", "addEditorCase", "trigger_negative", "sm")}
            ${button("添加：对比测试", "addEditorCase", "trigger_boundary", "sm")}
            ${button("添加：运行检查", "addEditorCase", "execution", "sm")}
        </div>`,
        footer(button("保存考题组", "saveTestSuite", "", "blue")), true);
}

function collectEditorSuite() {
    document.querySelectorAll(".caseEditorRow").forEach(row => {
        const idx = Number(row.dataset.idx);
        const c = editingSuite.cases[idx];
        if (!c) return;
        c.kind = row.querySelector(".caseKind")?.value || c.kind;
        c.title = row.querySelector(".caseTitle")?.value || "";
        c.expectedTrigger = c.kind !== "trigger_negative";
        if (c.kind === "execution") {
            c.command = row.querySelector(".caseCommand")?.value || "";
            const exp = row.querySelector(".caseExpect")?.value || "";
            c.expectContains = exp.split(",").map(x => x.trim()).filter(Boolean);
        } else {
            c.prompt = row.querySelector(".casePrompt")?.value || "";
            const rival = row.querySelector(".caseRival")?.value?.trim();
            c.competitorSkill = rival || null;
        }
    });
}

function openTestRunReport(run) {
    lastDialogReopen = () => openTestRunReport(run);
    if (!run) return notice("未找到该测试运行记录");
    const cls = run.overallStatus === "通过" ? "green" : (run.overallStatus === "失败" ? "red" : "amber");
    const hasTriggerFail = (run.caseResults || []).some(c => !c.passed && c.kind !== "execution");
    showDialog(`测试报告 · ${run.skillName}`, `
        <div class="flex">
            ${icon(run.agent, 18)}<strong>${esc(run.agentTitle)}${run.agentVersion ? " v" + esc(run.agentVersion) : ""}</strong>
            ${badge("结论：" + run.overallStatus, cls)}
            ${badge(L("AI：", "加载：") + uiLabel(run.loadingStatus), run.loadingStatus === "加载通过" ? "green" : (run.loadingStatus === "加载受阻" ? "red" : "amber"))}
            <div class="space"></div>
            <span class="muted">${new Date(run.date).toLocaleString("zh-CN", { hour12: false })} · ${run.durationMs}ms</span>
        </div>
        <section class="source">
            <strong>${L("第 2 步 · AI 能否看到这个 Skill", "Layer 2 · 加载验证依据")}</strong>
            ${run.loadingEvidence.map(ev => `<p class="advice" style="margin:5px 0">· ${esc(uiText(ev))}</p>`).join("")}
            <small class="muted" style="font-family:'SF Mono',Menlo,monospace">SKILL.md ${L("校验码", "指纹")}：${esc(run.skillDigest.slice(0, 16))} · ${L("文件夹", "目录树")}：${esc(run.treeRevision.slice(0, 20))}</small>
        </section>
        <div class="sectionHead"><h3>${L("第 3 步 · 考题复查明细", "Layer 3 · 触发与执行回归明细")}（${run.passedCount}/${run.caseResults.length} 通过）</h3></div>
        ${run.caseResults.length ? run.caseResults.map(c => `<div class="caseCard ${c.passed ? "pass" : "fail"}">
            <div class="flex">
                ${badge(c.passed ? L("通过", "PASS") : L("未通过", "FAIL"), c.passed ? "green" : "red")}
                ${badge(caseKindLabel(c.kind), "muted")}
                <strong>${esc(c.title)}</strong>
                <div class="space"></div>
                <span class="muted">${c.durationMs}ms</span>
            </div>
            <p class="reasonText" style="margin:6px 0 4px">${esc(c.detail)}</p>
            ${c.topMatches?.length ? `<div class="scoreList">
                ${c.topMatches.map(m => `<div class="scoreRow">
                    <code title="${esc(m.skillName)}">${m.skillName === run.skillName ? "★ " : ""}${esc(m.skillName)}${m.excludedByClause ? " (排除)" : ""}</code>
                    <div class="meter"><div class="meterBar ${m.skillName === run.skillName ? "" : "amber"}" style="width:${Math.min(100, Math.round(m.score * 100))}%"></div></div>
                    <span class="muted">${m.score.toFixed(2)}</span>
                </div>`).join("")}
            </div>` : ""}
            ${c.outputSnippet ? `<pre class="snippetPre" style="margin-top:8px">${esc(c.outputSnippet)}</pre>` : ""}
        </div>`).join("") : note("这个 Skill 还没出考题，目前只检查了 AI 能不能看到它。")}`,
        button("关闭", "close") +
        (hasTriggerFail ? button("优化简介", "openDescRefine", JSON.stringify({ skill: run.skillName, competitor: "" }), "", "edit") : "") +
        button("重新运行", "runTests", JSON.stringify({ skillName: run.skillName, agent: run.agent }), "blue", "play"), true);
}

function lineDiff(first, second) {
    if (first===second) return note("两份 SKILL.md 内容完全一致。");
    const left = first.split("\n"), right = second.split("\n");
    let a=0, b=0;
    const changes = [];
    function emit(prefix, line, type) {
        if (changes.length < 1600) changes.push(`<span class="${type}">${prefix} ${esc(line)}</span>`);
    }
    while (a<left.length || b<right.length) {
        if (left[a]===right[b]) {
            emit(" ",left[a],"");
            a++; b++;
            continue;
        }
        if (a>=left.length) { emit("+",right[b++],"added"); continue; }
        if (b>=right.length) { emit("−",left[a++],"removed"); continue; }
        const matchRight = right.slice(b,b+80).indexOf(left[a]);
        const matchLeft = left.slice(a,a+80).indexOf(right[b]);
        if (matchRight===-1 || (matchLeft>=0 && matchLeft<matchRight)) emit("−",left[a++],"removed");
        else emit("+",right[b++],"added");
    }
    return (changes.length===1600?note("预览前 1,600 行，完整内容可从安装来源查看。"):"")+
        `<pre class="diff">${changes.join("")}</pre>`;
}

function distinct() {
    const sources = new Map();
    for (const e of selected.entries) {
        if (e.digest && (!sources.has(e.real) || !e.link)) sources.set(e.real,e);
    }
    return [...sources.values()];
}
const options = (choices,current) => choices.map(([value,text])=>
    `<option value="${esc(value)}" ${value===current?"selected":""}>${esc(text)}</option>`).join("");
async function compare(left=0,right=1) {
    const sources = distinct();
    if (sources.length<2) throw new Error("至少需要两份可读取的 SKILL.md 才能对比。");
    const choices = sources.map((s,i)=>[i,short(s.real)]);
    const [a,b] = await Promise.all([left,right].map(i=>rpc("markdown",{path:sources[i].path})));
    showDialog("文件对比 · "+selected.name,
        `<label class="field">− 原文<select id="left">${options(choices,left)}</select></label>
        <label class="field">+ 对照<select id="right">${options(choices,right)}</select></label>
        ${lineDiff(a,b)}`,button("返回来源","section","source"),true);
}

function distribute(external, values={}) {
    const sources = external ? [[external,short(external)]] : distinct().map(e=>[e.path,short(e.real)]);
    if (!sources.length) throw new Error("当前没有可读取的原文件。");
    if (sources.length>1) sources.unshift(["","请选择原文件"]);
    const roots = scan.locations.map(r=>[r.key,r.title+"　"+short(r.path)]);
    const to = values.target || (at(page)?page:(!external && selected.entries[0].root==="shared"?"claude":"shared"));
    const methods = [
        ["link",L("直接共用","共享链接"),"修改源目录时，各入口一起生效。"],
        ["copy",L("单独复制","独立安装"),"复制完整文件夹，可独立更新。"],
        ["adapt",L("生成兼容版","适配副本"),L("按目标 Agent 支持情况自动去掉不兼容的额外设置项并单独安装。","按目标 Agent 能力画像清理不兼容扩展字段并独立安装。")],
        ["sync",L("更新副本","同步副本"),"先备份再替换目标下的同名独立副本。"]
    ];
    form = {external};
    const proposed = values.action || (external?"copy":"link");
    showDialog(external?"导入 Skill":"分发与适配 · "+selected.name,`
        <label class="field">来源<select id="source">${options(sources,values.source)}</select></label>
        <label class="field">安装到<select id="target">${options(roots,to)}</select></label>
        <div class="field">安装方式<div class="modes">
        ${methods.map(([key,title,note])=>`<label><input type="radio" name="method" value="${key}" ${proposed===key?"checked":""}>
            <span>${title}<small>${note}</small></span></label>`).join("")}</div></div>`,
        footer(button("预览变更","preview","","blue")));
}
const changeDetails = p => {
    const root = at(p.location);
    const installed = entryFor(p.request.source);
    const real = installed?.real;
    const restore = p.request.action==="restore";
    const destination = root?.title || p.location;
    const impacts = p.related.filter(path=>path!==p.destination).map(path=>fileLine(path)).join("");
    return `<div class="flex">${badge(restore?L("撤回还原","恢复变更"):actionLabel(p.request.action))}<strong>${esc(p.name)}</strong></div>
        ${note(uiText(p.details))}
        ${!restore?`<div class="label">来自哪里</div>${fileLine(real||p.request.source)}`:""}
        <div class="label">目标 · ${esc(destination)}</div><code class="dest">${esc(short(p.destination))}</code>
        ${impacts?`<div class="label">关联入口</div>${impacts}`:""}
        ${!restore?note(p.previous==="absent"?"可在操作记录中移除新增入口。":"目标会先完整自动备份到本机，可随时一键撤回还原。"):""}
        ${p.warnings.length?`<div class="message warning">${esc(uiText(p.warnings.join("\n")))}</div>`:""}`;
};
async function planChange(action,source,target="") {
    if (!source) throw new Error("请选择要使用的版本。");
    preview = await rpc("preview",{action,source,target});
    const p = preview.plan;
    const back = ["copy","sync","link","adapt"].includes(action) && form ? button("上一步","back") : "";
    showDialog("变更预览",changeDetails(p),footer(back+button("确认"+actionLabel(p.request.action),"apply","","blue")));
}

function showRecord(record) {
    const p = record.plan;
    const revert = ["applied","pending","restoring"].includes(record.state);
    showDialog("操作记录",changeDetails(p) + note(uiText(record.message)) +
        `<div class="label">操作时间</div><p>${new Date(record.date).toLocaleString("zh-CN")}</p>
        ${record.restored?note("已于 "+new Date(record.restored).toLocaleString("zh-CN")+" 恢复"):""}
        <div class="label">本机自动备份文件夹</div>${fileLine(data.store+"/Transactions/"+record.id)}`,
        button("关闭","close")+(revert ? button("预览恢复","restore",record.id,"blue") : ""));
}

function scope() {
    showDialog("扫描范围",`<strong>本机用户目录</strong>${scan.locations.filter(r=>!r.project).map(r=>fileLine(r.path)).join("")}
        <div class="sectionHead"><h3>项目目录</h3></div>
        ${scan.project?fileLine(scan.project):note("选择项目后，会一起扫描项目里的 Skill、外接工具设置和专属分组。")}`,
        (scan.project ? button("仅扫描本机","clearProject"):"") +button("选择项目","project","","blue","folder"));
}

let editingAgentKey = "";
function openAgentForm(key="") {
    const existing = key ? agentByKey(key) : null;
    editingAgentKey = existing ? existing.key : "";
    const rawUser = existing ? short(existing.userPath) : "";
    const rawConfig = existing?.config ? short(existing.config) : "";
    showDialog(existing ? "编辑自定义 Agent" : "添加自定义 Agent", `
        <label class="field">Agent 名称 *
            <input type="text" id="agentTitle" value="${esc(existing?.title || "")}" placeholder="例如：Devin / OpenClaw / 公司内部 Agent">
        </label>
        <label class="field">标识（选填）
            <input type="text" id="agentKey" value="${esc(existing?.key || "")}" placeholder="留空自动生成，如 devin" ${existing ? "disabled" : ""}>
        </label>
        <label class="field">所在文件夹（全电脑通用） *
            <div class="inputRow">
                <input type="text" id="agentPath" value="${esc(rawUser)}" placeholder="~/.myagent/skills 或绝对路径">
                ${button("选择目录","pickAgentDir","","sm","folder")}
            </div>
            <small class="hint">可填写尚不存在的目录，分发 Skill 时会自动创建。</small>
        </label>
        <label class="field">项目内文件夹（选填）
            <input type="text" id="agentProject" value="${esc(existing?.projectPath || "")}" placeholder="例如：.myagent/skills">
        </label>
        <label class="field">启动命令（选填）
            <input type="text" id="agentBin" value="${esc(existing?.executable ? short(existing.executable) : "")}" placeholder="例如：myagent">
        </label>
        <label class="field">配置文件 / MCP 配置路径（选填）
            <input type="text" id="agentConfig" value="${esc(rawConfig)}" placeholder="例如：~/.myagent/mcp.json">
        </label>
        <label class="checkRow">
            <input type="checkbox" id="agentShared" ${existing?.supportsShared ? "checked" : ""}>
            <span>也将 ~/.agents/skills 共享目录视为候选来源</span>
        </label>`,
        footer(button(existing ? "保存修改" : "添加并扫描","saveAgent","","blue")));
}

function confirmRemoveAgent(key) {
    const target = agentByKey(key);
    if (!target) return;
    showDialog("移除自定义 Agent",
        `<p>确定从 SkillDock 中移除 <strong>${esc(target.title)}</strong> 吗？</p>
         ${note("只会移除登记配置，不会删除该目录中的任何 Skill 文件。")}`,
        footer(button("确认移除","doRemoveAgent",key,"danger")));
}

async function applyPreview() {
    const action = preview.plan.request.action;
    const actionButton = $('button[data-do="apply"]');
    actionButton.disabled = true;
    actionButton.textContent = "正在复检…";
    errorBack = () => { actionButton.textContent = "请重新预览"; };
    try {
        const record = await rpc("apply",{token:preview.token});
        dialog.close();
        if (action==="disable") {page="library";tab="disabled";query="";}
        else if (action==="restore" && tab==="disabled") {tab="all";query="";}
        setBusyText("变更完成，正在重新扫描…");
        await load();
        notice(uiText(record.message));
    } catch (error) {
        await load();
        throw error;
    }
}

function loadingMetaForAction(action) {
    switch (action) {
        case "copyText": case "reveal": case "openFile": case "copyEnvCmds":
        case "project": case "import": case "relinkEntry": case "pickAgentDir": case "pickInitRegDir":
            return { silent: true };
        case "clearProject": return { text: "正在切换回本机目录并扫描…", immediate: true };
        case "apply": return { text: "正在执行变更并复检…", immediate: true };
        case "applyMCPSync": return { text: "正在写入 MCP 配置并复检…", immediate: true };
        case "applyGroupActivation": return { text: "正在执行分组切换并复检…", immediate: true };
        case "applyPullPreview": return { text: "正在拉取团队 Skill 并更新锁…", immediate: true };
        case "rollbackGroup": return { text: "正在还原分组变更…", immediate: true };
        case "rollbackMCPSync": return { text: "正在还原 MCP 配置…", immediate: true };
        case "runTests": case "runSkillTestsWithPicker": return { text: "正在运行复查测试…", immediate: true };
        case "runAllTests": return { text: "正在运行全部复查测试…", immediate: true };
        case "initTests": return { text: "正在生成测试考题…", immediate: true };
        case "saveTestSuite": return { text: "正在保存考题组…", immediate: true };
        case "lockAll": return { text: "正在计算校验码并锁定全部 Skill…", immediate: true };
        case "lockOne": return { text: "正在计算校验码并锁定…", immediate: true };
        case "unlockOne": return { text: "正在解除版本锁定…", immediate: true };
        case "batchLock": return { text: "正在批量锁定 Skill…", immediate: true };
        case "doBatchDistribute": return { text: "正在批量分发 Skill…", immediate: true };
        case "saveGroup": case "adoptGroup": case "quickAdoptBudgetGroup": return { text: "正在更新任务分组…", immediate: true };
        case "saveAgent": case "enableAgent": case "hideAgent": case "doRemoveAgent": return { text: "正在更新 Agent 并重新扫描…", immediate: true };
        case "saveRemote": return { text: "正在保存并订阅团队源…", immediate: true };
        case "syncRemoteOne": case "syncAllRemotes": return { text: "正在同步团队私有仓库…", immediate: true };
        case "doInitRegistry": return { text: "正在初始化团队仓库模板…", immediate: true };
        case "rebuildRegistry": return { text: "正在重建仓库清单并体检…", immediate: true };
        case "doPreviewPull": case "previewSyncLock": return { text: "正在预览团队源拉取计划…", immediate: true };
        case "initManifest": return { text: "正在生成项目配料清单…", immediate: true };
        case "savePolicyYAML": return { text: "正在保存策略并重新评估…", immediate: true };
        case "runCIGate": return { text: "正在运行自动体检（CI 门禁）…", immediate: true };
        case "probeMCP": return { text: "正在探测 MCP 连通性…", immediate: true };
        case "saveAuditConfig": return { text: "正在保存审计配置…", immediate: true };
        case "refreshAudit": return { text: "正在刷新审计日志…", immediate: true };
        case "doConfirmAction": return { text: pendingConfirmText || "正在执行操作…", immediate: true };
        case "compare": case "openCompareFor": return { text: "正在对比文件内容…", delay: 120 };
        case "diffLocked": return { text: "正在对比锁定版本差异…", delay: 120 };
        case "read": return { text: "正在读取 SKILL.md…", delay: 120 };
        case "openDescRefine": return { text: "正在分析简介边界…", delay: 120 };
        case "openMCPSnippet": return { text: "正在生成 MCP 配置片段…", delay: 120 };
        case "previewMCPSync": return { text: "正在生成 MCP 安全同步预览…", delay: 120 };
        case "sanitizeMCP": return { text: "正在生成密码脱敏预览…", delay: 120 };
        case "reassignMCPPort": return { text: "正在分配空闲端口并预览…", delay: 120 };
        case "previewGroupActivation": return { text: "正在预览分组切换影响…", delay: 120 };
        case "openPolicyEditor": return { text: "正在读取策略配置…", delay: 120 };
        case "quickAdapt": case "preview": case "disable": case "unlink": case "restore":
        case "fix": case "fixTmp": case "fixScriptPort": case "doLicenseFix": case "doDescRefine": case "quickDisableSkill":
            return { text: "正在生成变更预览…", delay: 120 };
        default:
            return { text: "正在读取…", delay: 140 };
    }
}

function handleDialog(action, value, element) {
    const meta = loadingMetaForAction(action);
    return task(async()=>{
        switch(action) {
            case "detail": return openDetails(value);
            case "issues": case "evidence": return openDetails(value,action,element?.dataset.agent);
            case "openTestsTab": return openDetails(value,"tests");
            case "section": return openDetails(selected.name,value);
            case "agentCaps": return openAgentCapabilities(value);
            case "scope": return scope();
            case "project":
                if (!await rpc("pickProject")) return;
                dialog.close();
                showBusyOverlay("正在切换项目并扫描…");
                return load();
            case "clearProject": dialog.close(); return load("clearProject");
            case "import": {
                const path = await rpc("pickSkill");
                if (path) distribute(path);
                return;
            }
            case "compare": return compare();
            case "read": {
                const markdown = await rpc("markdown",{path:value});
                mdViewState = { path: value, raw: markdown, mode: "rendered" };
                return showMarkdownDialog();
            }
            case "toggleMdMode":
                mdViewState.mode = mdViewState.mode === "raw" ? "rendered" : "raw";
                return showMarkdownDialog();
            case "openFile":
                return rpc("openFile", { path: value });
            case "doConfirmAction": {
                const fn = pendingConfirm;
                pendingConfirm = null;
                if (typeof fn === "function") return fn();
                return dialog.close();
            }
            case "close": lastDialogReopen = null; pendingConfirm = null; return dialog.close();
            case "copyText": {
                await rpc(action, { path: value });
                const origHTML = element.innerHTML;
                const hasText = element.textContent.trim().length > 0;
                if (hasText) {
                    element.innerHTML = `${icon("ok", 14)}已复制`;
                } else {
                    element.innerHTML = icon("ok", 16);
                }
                return setTimeout(() => { element.innerHTML = origHTML; }, 1200);
            }
            case "reveal": return rpc(action,{path:value});
            case "distribute": return distribute("");
            case "quickAdapt": {
                const cfg = JSON.parse(value);
                form = null;
                return planChange("adapt", cfg.source, cfg.target);
            }
            case "preview":
                form.values = {action:$('input[name="method"]:checked').value,
                               source:$("#source").value,target:$("#target").value};
                return planChange(form.values.action,form.values.source,form.values.target);
            case "back": return distribute(form.external,form.values);
            case "record": return showRecord(records.find(r=>r.id===value));
            case "disable": case "unlink": case "restore": case "fix":
                form = null;
                return planChange(action,value);
            case "relinkEntry": {
                const picked = await rpc("pickSkill");
                if (!picked) return;
                form = null;
                showBusyOverlay("正在生成重连预览…");
                return planChange("relink", value, picked);
            }
            case "fixTmp": {
                const info = JSON.parse(value);
                form = null;
                return planChange("fix-tmp", info.path, info.target);
            }
            case "fixScriptPort": {
                const info = JSON.parse(value);
                form = null;
                return planChange("fix-port", info.path, info.target);
            }
            case "openLicenseFix": {
                const s = item(value);
                const entry = s?.entries?.find(e => !e.link && e.digest);
                if (!entry) return notice("请对实体 Skill 目录补齐许可证");
                const allowed = data.effectivePolicy?.allowedLicenses?.length
                    ? data.effectivePolicy.allowedLicenses
                    : ["MIT", "Apache-2.0", "BSD-3-Clause", "Internal"];
                showDialog(`补齐许可证 · ${value}`, `
                    <input type="hidden" id="licenseFixPath" value="${esc(entry.path)}">
                    ${note("写入前将自动备份原目录，可随时从操作记录撤回。")}
                    <label class="field">选择许可证
                        <select id="licenseFixVal">${allowed.map(l => `<option value="${esc(l)}">${esc(l)}</option>`).join("")}</select>
                    </label>`,
                    footer(button("预览写入", "doLicenseFix", "", "blue")));
                return;
            }
            case "doLicenseFix": {
                form = null;
                return planChange("fix-license", $("#licenseFixPath").value, $("#licenseFixVal").value);
            }
            case "openDescRefine": {
                const info = JSON.parse(value);
                const s = item(info.skill);
                const entry = s?.entries?.find(e => !e.link && e.digest);
                if (!entry) return notice("未找到可修改的实体 Skill 目录");
                const sug = await rpc("suggestDescription", { skillName: info.skill, competitor: info.competitor || "" });
                showDialog(`优化触发简介 · ${info.skill}`, `
                    <input type="hidden" id="descRefinePath" value="${esc(entry.path)}">
                    ${note(sug.reason)}
                    <label class="field">修改后的简介（可手动微调，提交后先预览、可撤回）
                        <textarea id="descRefineText" style="min-height:110px">${esc(sug.suggestedDescription)}</textarea>
                    </label>`,
                    footer(button("预览写入", "doDescRefine", "", "blue")), true);
                return;
            }
            case "doDescRefine": {
                form = null;
                return planChange("update-desc", $("#descRefinePath").value, $("#descRefineText").value);
            }
            case "copyEnvCmds": {
                const s = item(value);
                if (!s) return;
                const lines = [];
                for (const i of s.issues) {
                    if (i.kind === "缺少命令" || i.kind === "运行环境版本") {
                        const m = i.advice.match(/参考安装(?:\/升级)?命令：([^（，]+)/);
                        if (m?.[1]) lines.push(m[1].trim());
                    } else if (i.kind === "缺少环境变量") {
                        const m = i.advice.match(/(export [A-Za-z0-9_]+="[^"]*")/);
                        if (m?.[1]) lines.push(m[1]);
                    }
                }
                const text = [...new Set(lines)].join("\n");
                if (!text) return notice("暂无可复制的环境配置命令");
                await rpc("copyText", { path: text });
                notice("已复制安装与环境变量配置命令");
                return;
            }
            case "quickBudgetGroup": {
                const firstGroup = (scan.groups || [])[0];
                if (!firstGroup) return openGroupForm(null);
                return openGroupActivateForm(firstGroup.id, value);
            }
            case "quickAdoptBudgetGroup": {
                const best = suggestedGroups[0];
                if (!best) return openGroupForm(null);
                const saved = await rpc("adoptSuggestedGroup", { id: best.id });
                await load();
                return openGroupActivateForm(saved.id, value);
            }
            case "reassignMCPPort": {
                const info = JSON.parse(value);
                const wrap = await rpc("previewMCPPortReassign", {
                    serverName: info.name,
                    agent: info.agent,
                    scope: info.scope || "user"
                });
                return showMCPSyncPreview(wrap);
            }
            case "apply": return applyPreview();

            // V2.0 Lockfile
            case "lockAll": {
                const lf = await rpc("lockSkills", {});
                await load();
                notice(`已锁定 ${lf.skills.length} 个 Skill 标准校验码`);
                return;
            }
            case "lockOne": {
                await rpc("lockSkills", { name: value });
                await load("scan", {}, { preserveScroll: true });
                if (dialog.open && selected?.name === value) openDetails(value, "lock");
                notice("已更新版本锁 · " + value);
                return;
            }
            case "unlockOne": {
                await rpc("unlockSkill", { name: value });
                await load("scan", {}, { preserveScroll: true });
                if (dialog.open && selected?.name === value) openDetails(value, "lock");
                notice("已解除锁定 · " + value);
                return;
            }
            case "diffLocked": {
                const s = item(value);
                const primary = s?.entries?.find(e => e.digest);
                if (!primary) return notice("未找到该 Skill 的当前 SKILL.md");
                const [lockedMD, currentMD] = await Promise.all([
                    rpc("lockedMarkdown", { name: value }),
                    rpc("markdown", { path: primary.path })
                ]);
                showDialog(
                    `锁定差异 · ${value}`,
                    `${note("− 锁定时的版本　　+ 当前磁盘上的版本")}${lineDiff(lockedMD, currentMD)}`,
                    footer(button("更新锁定为当前版本", "lockOne", value, "blue", "lock")),
                    true
                );
                return;
            }
            case "unlockAll":
                return confirmAction(
                    L("清空全部锁定记录", "清空锁文件"),
                    "确定要清空所有 Skill 的防改锁记录吗？清空后将不再检测文件改动，但不会删除任何 Skill 文件。",
                    "确认清空",
                    async () => {
                        await rpc("unlockSkill", { all: "1" });
                        dialog.close();
                        await load("scan", {}, { preserveScroll: true });
                        notice("已清空锁定记录");
                    },
                    "正在清空锁定记录…"
                );
            case "batchAddGroup": {
                if (!selectedSkills.size) return notice("请先勾选至少一个 Skill");
                return openGroupForm({ id: "", name: "", description: "", skills: [...selectedSkills] });
            }
            case "batchLock": {
                if (!selectedSkills.size) return notice("请先勾选至少一个 Skill");
                const names = [...selectedSkills];
                let ok = 0;
                for (let i = 0; i < names.length; i++) {
                    setBusyText(`正在锁定 ${i + 1}/${names.length}…`);
                    await rpc("lockSkills", { name: names[i] });
                    ok++;
                }
                setBusyText("锁定完成，正在重新扫描…");
                await load("scan", {}, { preserveScroll: true });
                notice(`已批量锁定 ${ok} 个 Skill`);
                return;
            }
            case "batchDistribute": {
                if (!selectedSkills.size) return notice("请先勾选至少一个 Skill");
                const roots = scan.locations.map(r => [r.key, r.title + "　" + short(r.path)]);
                showDialog(`批量分发 ${selectedSkills.size} 个 Skill`, `
                    <label class="field">目标安装目录<select id="batchTarget">${options(roots, scan.locations[0]?.key || "shared")}</select></label>
                    <div class="field">安装方式<div class="modes">
                        <label><input type="radio" name="batchMethod" value="link" checked><span>${L("直接共用", "共享链接")}<small>修改源目录时各入口同步生效。</small></span></label>
                        <label><input type="radio" name="batchMethod" value="copy"><span>${L("单独复制", "独立安装")}<small>复制完整文件夹。</small></span></label>
                        <label><input type="radio" name="batchMethod" value="adapt"><span>${L("生成兼容版", "适配副本")}<small>自动剔除目标不支持的开头设置。</small></span></label>
                    </div></div>
                    ${note("执行前会为每个已存在的目标自动备份，可在操作记录中逐条恢复。")}`,
                    footer(button("开始批量分发", "doBatchDistribute", "", "blue")));
                return;
            }
            case "doBatchDistribute": {
                const target = $("#batchTarget").value;
                const method = $('input[name="batchMethod"]:checked').value;
                const names = [...selectedSkills];
                let done = 0, failed = 0;
                for (let i = 0; i < names.length; i++) {
                    setBusyText(`正在分发 ${i + 1}/${names.length} · ${names[i]}…`);
                    const s = item(names[i]);
                    const src = s?.entries?.find(e => e.digest && !e.link) || s?.entries?.find(e => e.digest);
                    if (!src) { failed++; continue; }
                    try {
                        const prev = await rpc("preview", { action: method, source: src.path, target });
                        await rpc("apply", { token: prev.token });
                        done++;
                    } catch { failed++; }
                }
                dialog.close();
                batchMode = false;
                selectedSkills.clear();
                setBusyText("分发完成，正在重新扫描…");
                await load("scan", {}, { preserveScroll: true });
                notice(`批量分发完成 · 成功 ${done} 项${failed ? `，跳过/失败 ${failed} 项` : ""}`);
                return;
            }

            // V3.0 Task Groups
            case "newGroup": return openGroupForm(null);
            case "editGroup": return openGroupForm((scan.groups || []).find(g => g.id === value));
            case "groupFromCluster": {
                const info = JSON.parse(value);
                return openGroupForm({ id: "", name: info.name, description: "由功能重复的技能自动创建的隔离任务分组", skills: info.skills });
            }
            case "saveGroup": {
                const chosen = [...document.querySelectorAll('input[name="groupSkill"]:checked')].map(el => el.value);
                const saved = await rpc("saveGroup", {
                    id: $("#groupId").value,
                    name: $("#groupName").value,
                    description: $("#groupDesc").value,
                    scope: $("#groupScope").value,
                    skills: chosen.join(",")
                });
                dialog.close();
                await load();
                notice("已保存任务分组 · " + saved.name);
                return;
            }
            case "deleteGroup": {
                const g = (scan.groups || []).find(x => x.id === value);
                return confirmAction(
                    "删除任务分组",
                    `确定要删除任务分组 <strong>${esc(g?.name || value)}</strong> 吗？不会删除组内的 Skill 文件。`,
                    "确认删除",
                    async () => {
                        await rpc("deleteGroup", { id: value });
                        dialog.close();
                        await load("scan", {}, { preserveScroll: true });
                        notice("已删除任务分组");
                    },
                    "正在删除任务分组…"
                );
            }
            case "adoptGroup": {
                const saved = await rpc("adoptSuggestedGroup", { id: value });
                page = "groups"; tab = "groups";
                await load();
                notice("已采纳推荐分组 · " + saved.name);
                return;
            }
            case "activateGroup": return openGroupActivateForm(value);
            case "previewGroupActivation": {
                const wrap = await rpc("previewGroupActivation", {
                    groupId: $("#actGroupId").value,
                    targetLocation: $("#actTarget").value,
                    mode: $('input[name="actMode"]:checked').value,
                    adaptIfNeeded: $("#actAdapt").checked ? "1" : "0"
                });
                return showGroupActivationPreview(wrap);
            }
            case "applyGroupActivation": {
                const rec = await rpc("applyGroupActivation", { token: groupPreview.token });
                dialog.close();
                page = "groups"; tab = "history";
                setBusyText("切换完成，正在重新扫描…");
                await load();
                notice(uiText(rec.message));
                return;
            }
            case "rollbackGroup": {
                const rec = await rpc("rollbackGroupActivation", { id: value });
                await load();
                notice(uiText(rec.message));
                return;
            }

            // V3.0 MCP Redacted Sync, Snippet & In-Place Sanitize
            case "openMCPSnippet": return openMCPSnippetDialog(value);
            case "openMCPSync": return openMCPSyncForm(value);
            case "sanitizeMCP": {
                const info = JSON.parse(value);
                const wrap = await rpc("previewMCPSanitize", {
                    serverName: info.name,
                    agent: info.agent,
                    scope: info.scope || "user"
                });
                return showMCPSyncPreview(wrap);
            }
            case "openCompareFor": {
                selected = item(value);
                if (!selected) return notice("请重新扫描入口");
                return compare();
            }
            case "quickDisableSkill": {
                const s = item(value);
                if (!s) return notice("未找到该 Skill，请刷新");
                if (s.entries.length === 1) {
                    const entry = s.entries[0];
                    form = null;
                    return planChange(entry.link ? "unlink" : "disable", entry.path);
                }
                return openDetails(s.name, "source");
            }
            case "previewMCPSync": {
                const targets = [...document.querySelectorAll('input[name="syncTarget"]:checked')].map(el => el.value);
                const wrap = await rpc("previewMCPSync", {
                    serverName: $("#syncServer").value,
                    sourceAgent: $("#syncSourceAgent").value,
                    sourceScope: $("#syncSourceScope").value,
                    targetAgents: targets.join(","),
                    targetScope: $("#syncTargetScope").value,
                    overwrite: $("#syncOverwrite").checked ? "1" : "0"
                });
                return showMCPSyncPreview(wrap);
            }
            case "applyMCPSync": {
                const recs = await rpc("applyMCPSync", { token: mcpSyncPreview.token });
                dialog.close();
                page = "mcp"; tab = "syncHistory";
                setBusyText("同步完成，正在重新扫描…");
                await load();
                notice(`已完成 ${recs.length} 个 Agent 的安全同步并复查通过`);
                return;
            }
            case "rollbackMCPSync": {
                const rec = await rpc("rollbackMCPSync", { id: value });
                await load();
                notice(uiText(rec.message));
                return;
            }

            // V3.0 Test Center
            case "initTests": {
                const suite = await rpc("generateStarterTests", { skillName: value });
                await load();
                if (dialog.open && selected?.name === value) openDetails(value, "tests");
                notice(`已为 ${suite.skillName} 生成 ${suite.cases.length} 道考题`);
                return;
            }
            case "editTestSuite": return openTestSuiteEditor(value);
            case "addEditorCase": {
                collectEditorSuite();
                editingSuite.cases.push({
                    id: crypto.randomUUID ? crypto.randomUUID() : String(Date.now()),
                    title: caseKindLabel(value) || L("新考题", "新用例"),
                    kind: value,
                    prompt: "",
                    expectedTrigger: value !== "trigger_negative",
                    competitorSkill: null,
                    command: value === "execution" ? 'test -f "$SKILL_FILE" && echo "OK"' : null,
                    expectContains: value === "execution" ? ["OK"] : [],
                    expectNotContains: [],
                    timeoutSeconds: 15
                });
                return renderTestSuiteEditor();
            }
            case "removeEditorCase": {
                collectEditorSuite();
                editingSuite.cases.splice(Number(value), 1);
                return renderTestSuiteEditor();
            }
            case "saveTestSuite": {
                collectEditorSuite();
                const saved = await rpc("saveTestSuite", { suiteJson: JSON.stringify(editingSuite) });
                dialog.close();
                await load();
                if (selected?.name === saved.skillName) openDetails(saved.skillName, "tests");
                notice(`已保存 ${saved.skillName} 的 ${saved.cases.length} 道考题`);
                return;
            }
            case "deleteTestSuite":
                return confirmAction(
                    L("删除考题组", "删除测试集"),
                    `确定要删除 <strong>${esc(value)}</strong> 的全部考题吗？历史运行记录不会影响本机 Skill 文件。`,
                    "确认删除",
                    async () => {
                        await rpc("deleteTestSuite", { skillName: value });
                        dialog.close();
                        await load("scan", {}, { preserveScroll: true });
                        notice("已删除考题组 · " + value);
                    },
                    "正在删除考题组…"
                );
            case "runSkillTestsWithPicker": {
                const pickedAgent = $("#runTestAgent")?.value || "";
                const run = await rpc("runTests", { skillName: value, agent: pickedAgent });
                await load();
                return openTestRunReport(run);
            }
            case "runTests": {
                const cfg = JSON.parse(value);
                const run = await rpc("runTests", { skillName: cfg.skillName, agent: cfg.agent || "" });
                await load();
                return openTestRunReport(run);
            }
            case "runAllTests": {
                const runs = await rpc("runAllTests", {});
                page = "tests"; tab = "runs";
                await load();
                const pass = runs.filter(r => r.overallStatus === "通过").length;
                notice(`回归完成 · ${pass}/${runs.length} 套测试通过`);
                return;
            }
            case "viewTestRun": {
                const run = (scan.verification?.latestRuns || []).find(r => r.id === value);
                return openTestRunReport(run);
            }

            // Custom Agent management
            case "addAgent": return openAgentForm("");
            case "editAgent": return openAgentForm(value);
            case "pickAgentDir": {
                const picked = await rpc("pickAgentDir");
                if (picked && $("#agentPath")) $("#agentPath").value = picked;
                return;
            }
            case "saveAgent": {
                const saved = await rpc("saveAgent", {
                    oldKey: editingAgentKey,
                    key: $("#agentKey").value,
                    title: $("#agentTitle").value,
                    userPath: $("#agentPath").value,
                    projectPath: $("#agentProject").value,
                    executable: $("#agentBin").value,
                    config: $("#agentConfig").value,
                    supportsShared: $("#agentShared").checked ? "1" : "0"
                });
                dialog.close();
                await load();
                notice("已保存 Agent · " + saved.title);
                return;
            }
            case "enableAgent":
                await rpc("toggleAgent", { key: value, enabled: "1" });
                await load("scan", {}, { preserveScroll: true });
                notice("已接入 " + (agentByKey(value)?.title || value));
                return;
            case "hideAgent":
                await rpc("toggleAgent", { key: value, enabled: "0" });
                await load("scan", {}, { preserveScroll: true });
                notice("已隐藏这个自带支持");
                return;
            case "removeAgent": return confirmRemoveAgent(value);
            case "doRemoveAgent":
                await rpc("removeAgent", { key: value });
                dialog.close();
                await load();
                notice("已移除自定义 Agent");
                return;
            default:
                if (typeof handleTeamAction === "function") await handleTeamAction(action, value);
                return;
        }
    }, meta.text, meta);
}
dialog.addEventListener("change",e=>{
    if (["left","right"].includes(e.target.id)) {
        task(()=>compare(Number($("#left").value),Number($("#right").value)), "正在对比文件内容…", { delay: 120 });
    } else if (e.target.id === "snippetTargetAgent" && snippetContext) {
        task(()=>openMCPSnippetDialog(snippetContext, e.target.value), "正在生成 MCP 配置片段…", { delay: 120 });
    } else if (e.target.classList.contains("caseKind") && editingSuite) {
        collectEditorSuite();
        renderTestSuiteEditor();
    }
});
