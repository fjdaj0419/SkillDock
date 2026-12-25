"use strict";

let pullPreview = null;
let lastCIGate = null;
let lastMCPProbes = null;

function teamStatusBadge(status) {
    if (status === "yanked") return badge(L("紧急撤回", "yanked"), "red");
    if (status === "deprecated") return badge(L("已废弃", "deprecated"), "amber");
    return badge(L("正常可用", "active"), "green");
}

function policyViolationActions(v) {
    const btns = [];
    const target = v.target || "";
    const remotes = scan.remotes || [];
    const mcpServers = scan.mcp?.servers || [];
    if (v.rule === "allowedRemotes") {
        const remote = remotes.find(r => r.name === target || r.id === target || r.url === target);
        if (remote) btns.push(button("移除未批准源", "removeRemote", remote.id, "sm danger"));
    } else if (v.rule === "deniedSkills" || v.rule === "blockRiskyScripts") {
        if (item(target)) btns.push(button("先停用", "quickDisableSkill", target, "sm danger"));
    } else if (v.rule === "requiredSkills") {
        if (remotes.length) {
            const payload = JSON.stringify({ remoteId: remotes[0].id, skill: target });
            btns.push(button("从团队源补齐", "quickPullSkill", payload, "sm blue", "sync"));
        }
    } else if (v.rule === "allowedAgents") {
        const ag = (scan.catalog || scan.agents || []).find(a => a.title === target || a.key === target);
        if (ag && ag.builtin && !["codex", "claude"].includes(ag.key)) {
            btns.push(button("隐藏 AI", "hideAgent", ag.key, "sm"));
        }
    } else if (v.rule === "blockPlaintextSecrets") {
        if (target.startsWith("MCP:")) {
            const rest = target.slice(4);
            const atIdx = rest.lastIndexOf("@");
            if (atIdx > 0) {
                const name = rest.slice(0, atIdx);
                const agent = rest.slice(atIdx + 1);
                const srv = mcpServers.find(s => s.name === name && s.agent === agent);
                const payload = JSON.stringify({ name, agent, scope: srv?.scope || "user" });
                btns.push(button("一键脱敏", "sanitizeMCP", payload, "sm blue", "wrench"));
            }
        } else {
            const s = item(target);
            const fixable = s?.entries?.find(e => e.fixable);
            if (fixable) {
                btns.push(button("预览脱敏", "fix", fixable.path, "sm blue", "wrench"));
            } else if (s) {
                btns.push(button("先停用", "quickDisableSkill", target, "sm danger"));
            }
        }
    } else if (v.rule === "blockYanked") {
        const alert = (scan.registryAlerts || []).find(a => a.skillName === target && a.status === "yanked");
        if (alert?.replacement) {
            const payload = JSON.stringify({ remoteId: alert.remoteId, skill: alert.replacement });
            btns.push(button(`换成 ${alert.replacement}`, "quickPullSkill", payload, "sm blue", "sync"));
            if (item(target)) btns.push(button("停用当前", "quickDisableSkill", target, "sm"));
        } else if (item(target)) {
            btns.push(button("停用当前", "quickDisableSkill", target, "sm danger"));
        }
    } else if (v.rule === "requireLicense" || v.rule === "allowedLicenses") {
        if (item(target)) btns.push(button("补齐许可", "openLicenseFix", target, "sm blue", "wrench"));
    } else if (v.rule === "allowedMCPTransports" && target.startsWith("MCP:")) {
        const rest = target.slice(4);
        const atIdx = rest.lastIndexOf("@");
        if (atIdx > 0) {
            const name = rest.slice(0, atIdx);
            const agent = rest.slice(atIdx + 1);
            const srv = mcpServers.find(s => s.name === name && s.agent === agent);
            if (srv?.configPath) btns.push(button("打开配置", "reveal", srv.configPath, "sm", "folder"));
        }
    }
    return btns.slice(0, 2).join("");
}

function teamView(matches) {
    const remotes = scan.remotes || [];
    const alerts = scan.registryAlerts || [];
    const policy = scan.policy || { active: false, passed: true, violations: [], summary: "尚未配置策略" };
    const registries = data.remoteRegistries || {};
    const manifest = data.manifest || null;
    const projectLock = data.projectLock || null;

    if (tab === "remotes") {
        const alertBanner = alerts.length ? `<div class="lockBanner" style="border-left-color:${alerts.some(a => a.status === "yanked") ? "#b82034" : "#c97b0b"}">
            <div>
                <strong>${L("团队源版本提醒", "仓库生命周期告警")}（${alerts.length}）</strong>
                <div class="muted" style="font-size:12px;margin-top:3px">
                    ${alerts.slice(0, 3).map(a => `${a.skillName}：${a.status === "yanked" ? L("紧急撤回", "yanked") : (a.status === "deprecated" ? L("已废弃", "deprecated") : "有新版")}`).join(" · ")}
                </div>
            </div>
            <div class="flex" style="gap:6px">
                ${alerts.some(a => a.status === "yanked") ? badge("撤回 " + alerts.filter(a => a.status === "yanked").length, "red") : ""}
                ${alerts.some(a => a.status === "deprecated") ? badge("废弃 " + alerts.filter(a => a.status === "deprecated").length, "amber") : ""}
                ${alerts.some(a => a.status === "update-available") ? badge("可更新 " + alerts.filter(a => a.status === "update-available").length, "") : ""}
            </div>
        </div>` : "";

        const list = remotes.filter(r => matches(r.name, r.url, r.branch, r.registryName || ""));
        if (!list.length) {
            return alertBanner + empty(
                L("尚未添加团队私有仓库", "尚未订阅团队私有源"),
                L("点击右上角「添加团队源」接入公司私有 Git 仓库，即可统一拉取、校验防篡改指纹并接收撤回提醒。", "支持 HTTPS / SSH / git@ / file:// 或本地 Git 仓库，自动校验 registry.json 与 SHA-256 指纹。")
            ) + `<div style="display:flex;justify-content:center;gap:8px;margin-top:8px">
                ${button(L("添加团队源", "订阅私有源"), "openAddRemote", "", "blue", "plus")}
                ${button(L("初始化空仓库模板", "初始化仓库模板"), "openInitRegistry", "", "")}
            </div>`;
        }

        return alertBanner + `<div class="groupGrid">${list.map(r => {
            const reg = registries[r.id];
            const regSkills = reg?.skills || [];
            return `<article class="v3Card">
                <div class="flex">
                    ${icon("repo", 16)}<strong>${esc(r.name)}</strong>
                    ${badge(r.branch, "muted")}
                    <div class="space"></div>
                    ${r.lastError ? badge("同步异常", "red") : badge(r.lastCommit ? r.lastCommit : "待同步", r.lastCommit ? "green" : "amber")}
                </div>
                <div class="file"><code>${esc(r.url)}</code>${tool("copy", "复制地址", "copyText", r.url)}</div>
                <small class="muted">${r.lastSyncedAt ? "最近同步：" + new Date(r.lastSyncedAt).toLocaleString("zh-CN", { hour12: false }) : "尚未拉取缓存"} · ${r.skillCount || regSkills.length} 个 Skill${reg?.mcpTemplates?.length ? ` · ${reg.mcpTemplates.length} 个 MCP 模板` : ""}</small>
                ${r.lastError ? `<div class="message error" style="margin:2px 0">${esc(r.lastError)}</div>` : ""}
                ${regSkills.length ? `<div class="chipRow">${regSkills.slice(0, 10).map(rs =>
                    `<span class="badge ${rs.status === "yanked" ? "red" : (rs.status === "deprecated" ? "amber" : "muted")}" title="${esc(rs.deprecatedMessage || rs.description || "")}">${esc(rs.name)} ${rs.version ? "v" + esc(rs.version) : ""}</span>`
                ).join("")}${regSkills.length > 10 ? badge("+" + (regSkills.length - 10), "muted") : ""}</div>` : ""}
                <div class="v3CardFoot">
                    ${button(L("预览并拉取", "预览/拉取"), "openPullRemote", r.id, "sm blue", "sync")}
                    ${button("更新索引", "syncRemoteOne", r.id, "sm")}
                    <div class="space"></div>
                    ${tool("trash", "移除团队源", "removeRemote", r.id)}
                </div>
            </article>`;
        }).join("")}</div>`;
    }

    if (tab === "manifest") {
        if (!scan.project) {
            return empty(
                L("请先选择一个项目文件夹", "未选择项目目录"),
                L("项目级清单（skilldock.manifest.json）和可提交配料表（skilldock.lock.json）随代码仓库一起保存，新人拉完代码一键对齐。", "点击左上角「本机」切换至目标项目目录后，即可生成或对齐项目级 skilldock.manifest.json 与 skilldock.lock.json。")
            );
        }
        const mCard = `<div class="lockBanner">
            <div>
                <strong>${manifest ? L("项目配料清单已就绪", "skilldock.manifest.json") : L("尚未建立项目配料清单", "尚未初始化 skilldock.manifest.json")}</strong>
                <div class="muted" style="font-size:12px;margin-top:3px">
                    ${manifest
                        ? `项目「${esc(manifest.name)}」· ${manifest.remotes?.length || 0} 个源 · ${manifest.skills?.length || 0} 个声明 Skill`
                        : L("生成后会记录当前项目依赖的团队源与 Skill 列表，方便提交到项目 Git。", "生成后可随业务仓库提交，团队成员执行 sync-lock 即可对齐一致版本。")}
                </div>
            </div>
            <div class="flex" style="gap:6px">
                ${button(manifest ? "重新生成清单" : "初始化清单", "initManifest", "", manifest ? "" : "blue", "plus")}
                ${manifest ? button(L("一键对齐项目版本", "预览 sync-lock"), "previewSyncLock", "", "blue", "sync") : ""}
            </div>
        </div>`;

        const lockEntries = projectLock?.entries || [];
        const lockSection = lockEntries.length
            ? `<div class="sectionHead"><h3>${L("项目锁定记录", "skilldock.lock.json")}（${lockEntries.length}）</h3><span class="muted">最后更新：${new Date(projectLock.updatedAt).toLocaleString("zh-CN", { hour12: false })}</span></div>
                <div class="records">${lockEntries.filter(e => matches(e.name, e.remote, e.version)).map(e => `<article class="record">
                    <div>${skillArt(e.name)}</div>
                    <div class="recordInfo">
                        <div class="flex" style="gap:6px"><strong>${esc(e.name)}</strong>${teamStatusBadge(e.status)}${badge("v" + e.version, "muted")}${e.license ? badge(e.license, "muted") : ""}</div>
                        <span>来自：${esc(e.remote)} · commit ${esc(e.commit || "-")}</span>
                        <small>指纹 ${esc((e.treeRevision || "").slice(0, 22))}</small>
                    </div>
                </article>`).join("")}</div>`
            : note(L("尚未生成 skilldock.lock.json。执行「一键对齐项目版本」并应用后会自动写入项目根目录。", "尚未生成 skilldock.lock.json。应用 pull 或 sync-lock 后将自动更新。"));

        return mCard + lockSection;
    }

    if (tab === "policy") {
        const banner = `<div class="lockBanner" style="border-left-color:${policy.passed ? "#0a6f56" : "#b82034"}">
            <div>
                <strong>${esc(policy.policyName || L("未配置安全规矩", "未配置策略"))}</strong>
                <div class="muted" style="font-size:12px;margin-top:3px">${esc(policy.summary)}${policy.sourcePath ? " · " + esc(short(policy.sourcePath)) : ""}</div>
            </div>
            <div class="flex" style="gap:6px">
                ${badge(policy.active ? (policy.passed ? "合规通过" : "存在违规") : "未启用", policy.active ? (policy.passed ? "green" : "red") : "muted")}
                ${button(policy.active ? "编辑策略 YAML" : "生成默认策略", "openPolicyEditor", "", "blue", "shield")}
            </div>
        </div>`;

        const violations = (policy.violations || []).filter(v => matches(v.rule, v.target, v.detail));
        if (!policy.active) {
            return banner + empty(
                L("还没有配置团队安全规矩", "尚未检测到 policy.yaml"),
                L("配置后可拦住写死的密码、危险脚本、紧急撤回的版本，以及未批准的来源。", "在项目根目录、团队私有仓库或本机 Store 创建 policy.yaml，即可启用自动合规检查与拉取拦截。")
            );
        }
        if (!violations.length) {
            return banner + empty("全部符合团队策略", "当前扫描的 Skill、MCP、订阅源与 Agent 均未命中阻断规则。");
        }
        return banner + `<div class="records">${violations.map(v => {
            const acts = policyViolationActions(v);
            return `<article class="record conflictRow">
            <div class="recordInfo">
                <div class="flex" style="gap:6px">${badge(v.rule, "navy")}${badge(v.severity === "high" ? "高风险" : "中风险", v.severity === "high" ? "red" : "amber")}<strong>${esc(v.target)}</strong></div>
                <span>${esc(uiText(v.detail))}</span>
                <small>${esc(uiText(v.advice))}</small>
                ${acts ? `<div class="actionRow">${acts}</div>` : ""}
            </div>
        </article>`;
        }).join("")}</div>`;
    }

    // tab === "ci"
    const headerCard = `<div class="lockBanner">
        <div>
            <strong>${L("上架前自动体检（CI 门禁）", "CI/CD 发布质量门禁")}</strong>
            <div class="muted" style="font-size:12px;margin-top:3px">${L("一次性检查格式、密码泄露、提示词注入、团队规矩、内存占用、抢活冲突与复查考题，可导出评论报告或安全扫描文件。", "执行与 `skilldock ci-gate --strict` 相同的全量发布门禁，生成 Markdown PR 评论与 SARIF 2.1.0 报告。")}</div>
        </div>
        <div class="flex" style="gap:6px">
            ${button(L("运行自动体检", "运行 CI 门禁"), "runCIGate", "", "blue", "play")}
            ${button("初始化仓库模板", "openInitRegistry", "", "")}
        </div>
    </div>`;
    if (!lastCIGate) {
        return headerCard + empty("点击「运行自动体检」生成实时门禁报告", "也支持命令行：skilldock ci-gate --strict --format markdown / sarif");
    }
    return headerCard + `<div class="lockBanner" style="border-left-color:${lastCIGate.passed ? "#0a6f56" : "#b82034"}">
        <div><strong>${lastCIGate.passed ? "✅ 门禁通过（允许发布）" : "❌ 门禁拦截（存在阻断项）"}</strong>
        <div class="muted" style="font-size:12px">${new Date(lastCIGate.timestamp).toLocaleString("zh-CN", { hour12: false })} · exit code ${lastCIGate.exitCode}</div></div>
        <div class="flex" style="gap:6px">
            ${button("复制 PR Markdown", "copyText", lastCIGate.markdown, "sm")}
            ${button("复制 SARIF", "copyText", lastCIGate.sarif, "sm")}
        </div>
    </div>
    <div class="records">${(lastCIGate.checks || []).map(c => {
        const canRebuild = !c.passed && c.name.includes("仓库索引完整性") && Boolean(lastCIGate.repoPath);
        return `<article class="record conflictRow">
        <div class="recordInfo">
            <div class="flex" style="gap:6px">
                ${badge(c.passed ? "通过" : (c.blocking ? "阻断" : "预警"), c.passed ? "green" : (c.blocking ? "red" : "amber"))}
                ${badge(c.blocking ? "阻断项" : "提示项", "muted")}
                <strong>${esc(c.name)}</strong>
            </div>
            <span>${esc(c.summary)}</span>
            ${(c.findings || []).length ? `<small>${c.findings.slice(0, 6).map(esc).join("\n")}</small>` : ""}
            ${canRebuild ? `<div class="actionRow">${button("重建清单", "rebuildRegistry", lastCIGate.repoPath, "sm blue", "sync")}</div>` : ""}
        </div>
    </article>`;
    }).join("")}</div>`;
}

function auditView(matches) {
    const events = data.auditEvents || [];
    const cfg = data.auditConfig || { enabled: false, webhookURL: "", authEnvVar: "SKILLDOCK_AUDIT_TOKEN" };

    if (tab === "mcpServer") {
        const cliPath = "skilldock";
        const roSnippet = JSON.stringify({
            mcpServers: {
                skilldock: { command: cliPath, args: ["mcp-serve", "--read-only"] }
            }
        }, null, 2);
        const rwSnippet = JSON.stringify({
            mcpServers: {
                skilldock: { command: cliPath, args: ["mcp-serve"] }
            }
        }, null, 2);
        const tomlSnippet = `[mcp_servers.skilldock]\ncommand = "${cliPath}"\nargs = ["mcp-serve", "--read-only"]`;

        const probeSection = lastMCPProbes
            ? `<div class="sectionHead"><h3>${L("外接工具连通性探测结果", "MCP 连通性探测")}（${lastMCPProbes.filter(p => p.reachable).length}/${lastMCPProbes.length} 可达）</h3></div>
               <div class="records">${lastMCPProbes.map(p => `<article class="record">
                   <div class="recordInfo">
                       <div class="flex" style="gap:6px">${badge(p.reachable ? "可达" : "不可达", p.reachable ? "green" : "red")}${badge(p.transport, "muted")}<strong>${esc(p.serverName)}</strong><span class="muted">${esc(p.agentTitle)}</span></div>
                       <span>${esc(p.detail)}</span>
                       <small>耗时 ${p.latencyMs}ms · 作用域 ${esc(p.scope)}</small>
                   </div>
               </article>`).join("")}</div>`
            : "";

        return `<div class="lockBanner">
            <div>
                <strong>${L("把 SkillDock 变成 AI 可调用的诊断工具", "SkillDock 对外 MCP 诊断服务")}</strong>
                <div class="muted" style="font-size:12px;margin-top:3px">${L("让 AI 助手也能直接查询 Skill 状态、预算与冲突；默认推荐只读安全模式，输出前会自动隐去密码。", "通过 stdio JSON-RPC 2.0 暴露 10 个诊断工具与 4 类只读资源，默认推荐 <code>--read-only</code> 安全模式，所有输出自动脱敏。")}</div>
            </div>
            <div class="flex" style="gap:6px">
                ${button(L("探测 MCP 连通性", "探测连通性"), "probeMCP", "", "blue", "sync")}
            </div>
        </div>
        <div class="groupGrid">
            <article class="v3Card">
                <div class="flex"><strong>Claude / Cursor / 通用 JSON（只读推荐）</strong><div class="space"></div>${button("复制", "copyText", roSnippet, "sm", "copy")}</div>
                <pre class="snippetPre">${esc(roSnippet)}</pre>
            </article>
            <article class="v3Card">
                <div class="flex"><strong>Codex / Kimi TOML（只读推荐）</strong><div class="space"></div>${button("复制", "copyText", tomlSnippet, "sm", "copy")}</div>
                <pre class="snippetPre">${esc(tomlSnippet)}</pre>
            </article>
            <article class="v3Card">
                <div class="flex"><strong>JSON（允许执行回归测试）</strong><div class="space"></div>${button("复制", "copyText", rwSnippet, "sm", "copy")}</div>
                <pre class="snippetPre">${esc(rwSnippet)}</pre>
            </article>
        </div>
        <section class="source" style="margin-top:12px">
            <div class="label">已暴露的工具（10）</div>
            <div class="chipRow" style="margin-top:6px">
                ${["skilldock_scan", "skilldock_matrix", "skilldock_diagnose", "skilldock_budget", "skilldock_overlap", "skilldock_mcp_audit", "skilldock_policy_check", "skilldock_registry_status", "skilldock_verify", "skilldock_run_tests"].map(t => badge(t, "navy")).join("")}
            </div>
            <div class="label" style="margin-top:12px">已暴露的资源（4）</div>
            <div class="chipRow" style="margin-top:6px">
                ${["skilldock://inventory", "skilldock://policy", "skilldock://audit", "skilldock://registry/alerts"].map(u => badge(u, "muted")).join("")}
            </div>
        </section>` + probeSection;
    }

    // tab === "events"
    const topBar = `<div class="lockBanner">
        <div>
            <strong>${L("操作审计账本（自动隐去密码）", "追加式 JSONL 审计日志")}</strong>
            <div class="muted" style="font-size:12px;margin-top:3px">共 ${events.length} 条记录 · Webhook 上报：${cfg.enabled ? esc(cfg.webhookURL) : "未开启"} · 所有密钥写入前强制脱敏</div>
        </div>
        <div class="flex" style="gap:6px">
            ${button("配置 Webhook", "openAuditConfig", "", "sm")}
            ${button("刷新", "refreshAudit", "", "sm blue", "scan")}
        </div>
    </div>`;
    const list = events.filter(e => matches(e.action, e.target, e.actor, e.device, e.detail, e.outcome));
    if (!list.length) {
        return topBar + empty("暂无审计事件", "分发、同步、策略检查、仓库拉取与 MCP 调用等行为会自动记录在 audit.jsonl。");
    }
    return topBar + `<div class="records">${list.map(e => `<article class="record conflictRow">
        <div class="recordInfo">
            <div class="flex" style="gap:6px;flex-wrap:wrap">
                ${badge(e.outcome === "ok" ? "成功" : (e.outcome === "blocked" ? "已拦截" : "失败"), e.outcome === "ok" ? "green" : (e.outcome === "blocked" ? "amber" : "red"))}
                ${badge(e.action, "navy")}
                <strong>${esc(e.target)}</strong>
                ${!e.policyPassed ? badge("策略未过", "red") : ""}
            </div>
            <span>${esc(e.detail)}</span>
            <small>${new Date(e.timestamp).toLocaleString("zh-CN", { hour12: false })} · ${esc(e.actor)} @ ${esc(e.device)}${e.afterRevision ? " · " + esc(e.afterRevision.slice(0, 18)) : ""}</small>
        </div>
    </article>`).join("")}</div>`;
}

// MARK: V4.0 Dialogs
function openAddRemoteDialog() {
    showDialog(L("添加团队私有仓库", "订阅团队私有 Git 源"), `
        <label class="field">源名称 *
            <input type="text" id="remoteName" placeholder="例如：company-skills">
        </label>
        <label class="field">Git 仓库地址（或本地目录） *
            <input type="text" id="remoteURL" placeholder="git@github.com:org/skills.git 或 https://... 或 /path/to/repo">
            <small class="hint">直接复用本机 SSH Key / Git 凭证，不在 SkillDock 内保存任何账号密码。</small>
        </label>
        <label class="field">分支
            <input type="text" id="remoteBranch" value="main">
        </label>`,
        footer(button("保存并订阅", "saveRemote", "", "blue")));
}

function openInitRegistryDialog() {
    showDialog("初始化团队私有仓库模板", `
        ${note("将在目标目录创建标准 V4 仓库结构：skills/、bundles/、mcp-templates/、policy.yaml、CODEOWNERS、.github/workflows/skilldock-gate.yml 与 registry.json。")}
        <label class="field">仓库目录路径 *
            <div class="inputRow">
                <input type="text" id="initRegPath" placeholder="例如：~/Projects/team-skills">
                ${button("选择目录", "pickInitRegDir", "", "sm")}
            </div>
        </label>
        <label class="field">仓库显示名称
            <input type="text" id="initRegName" value="团队 Skill 私有仓库">
        </label>`,
        footer(button("立即初始化", "doInitRegistry", "", "blue")));
}

function openPullRemoteDialog(remoteId) {
    const r = (scan.remotes || []).find(x => x.id === remoteId);
    const roots = scan.locations.map(loc => [loc.key, `${loc.title}　${short(loc.path)}`]);
    const defaultLoc = scan.locations.find(x => x.key === "project-shared")?.key || "shared";
    showDialog(`从「${r?.name || remoteId}」预览并拉取`, `
        <input type="hidden" id="pullRemoteId" value="${esc(remoteId)}">
        <label class="field">目标安装位置
            <select id="pullTarget">${options(roots, defaultLoc)}</select>
        </label>
        <label class="field">指定 Skill（留空表示同步全部）
            <input type="text" id="pullSkills" placeholder="例如：code-review, api-doc">
        </label>
        <label class="checkRow"><input type="checkbox" id="pullAdapt" checked><span>目标 Agent 字段不兼容时自动生成适配副本</span></label>
        <label class="checkRow"><input type="checkbox" id="pullForce"><span>强制覆盖本地改动（仍会先完整备份可回滚）</span></label>`,
        footer(button("预览拉取计划", "doPreviewPull", "", "blue")));
}

function showPullPreview(wrap) {
    pullPreview = wrap;
    const html = wrap.plans.map(p => `
        <section class="source">
            <div class="flex"><strong>${esc(p.remoteName)} → ${esc(at(p.targetLocation)?.title || p.targetLocation)}</strong>
            <div class="space"></div>
            ${badge("安装 " + p.installCount, "green")}
            ${badge("升级 " + p.upgradeCount, "")}
            ${p.blockedCount ? badge("拦截 " + p.blockedCount, "red") : ""}
            ${p.conflictCount ? badge("冲突 " + p.conflictCount, "amber") : ""}
            </div>
            ${(p.items || []).map(it => `<div class="caseCard ${it.action === "blocked" ? "fail" : (it.action === "install" || it.action === "upgrade" ? "pass" : "")}">
                <div class="flex">
                    ${badge(it.action, it.action === "blocked" ? "red" : (it.action === "conflict" ? "amber" : (it.action === "skip" ? "muted" : "green")))}
                    <strong>${esc(it.skillName)}</strong>
                    ${badge("v" + it.registryVersion, "muted")}
                    ${teamStatusBadge(it.status)}
                </div>
                <p class="advice" style="margin:4px 0 0">${esc(uiText(it.reason))}</p>
            </div>`).join("")}
        </section>`).join("");
    const hasActionable = wrap.plans.some(p => p.installCount + p.upgradeCount > 0);
    showDialog(wrap.isSyncLock ? "项目锁对齐预览（sync-lock）" : "团队源拉取预览", html,
        footer(hasActionable ? button("确认执行并更新锁", "applyPullPreview", "", "blue") : button("关闭", "close", "", "blue")), true);
}

async function openPolicyEditorDialog() {
    const yamlText = await rpc("renderPolicy");
    showDialog("编辑团队安全策略（policy.yaml）", `
        ${note("保存后将立即参与扫描评估、拉取拦截与 CI/CD 门禁校验。")}
        <label class="field">policy.yaml 内容
            <textarea id="policyYAML" style="min-height:300px">${esc(yamlText)}</textarea>
        </label>`,
        footer(button("保存策略", "savePolicyYAML", "", "blue")), true);
}

function openAuditConfigDialog() {
    const cfg = data.auditConfig || { enabled: false, webhookURL: "", authEnvVar: "SKILLDOCK_AUDIT_TOKEN" };
    showDialog("审计 Webhook 上报设置", `
        ${note("可选：将脱敏后的审计事件异步 POST 到企业审计服务。令牌仅从指定环境变量读取，绝不落盘。")}
        <label class="checkRow"><input type="checkbox" id="auditEnabled" ${cfg.enabled ? "checked" : ""}><span>启用 Webhook 上报</span></label>
        <label class="field" style="margin-top:10px">Webhook URL
            <input type="text" id="auditURL" value="${esc(cfg.webhookURL || "")}" placeholder="https://audit.example.com/ingest">
        </label>
        <label class="field">Bearer Token 环境变量名
            <input type="text" id="auditEnv" value="${esc(cfg.authEnvVar || "SKILLDOCK_AUDIT_TOKEN")}">
        </label>`,
        footer(button("保存设置", "saveAuditConfig", "", "blue")));
}

async function handleTeamAction(action, value) {
    switch (action) {
        case "openAddRemote": openAddRemoteDialog(); return true;
        case "saveRemote": {
            const saved = await rpc("addRemote", {
                name: $("#remoteName").value,
                url: $("#remoteURL").value,
                branch: $("#remoteBranch").value
            });
            dialog.close();
            await load();
            notice("已添加团队源 · " + saved.name);
            return true;
        }
        case "removeRemote": {
            const r = (scan.remotes || []).find(x => x.id === value);
            confirmAction(
                L("移除团队源", "移除私有源订阅"),
                `确定移除团队源 <strong>${esc(r?.name || value)}</strong> 吗？已拉取安装到本地的 Skill 文件不会被删除。`,
                "确认移除",
                async () => {
                    await rpc("removeRemote", { id: value });
                    dialog.close();
                    await load("scan", {}, { preserveScroll: true });
                    notice("已移除团队源");
                },
                "正在移除团队源…"
            );
            return true;
        }
        case "syncRemoteOne": {
            const res = await rpc("syncRemote", { id: value });
            await load();
            notice(`已同步 ${res.length} 个团队源`);
            return true;
        }
        case "syncAllRemotes": {
            const res = await rpc("syncRemote", { id: "" });
            await load();
            notice(`已同步全部 ${res.length} 个团队源`);
            return true;
        }
        case "openInitRegistry": openInitRegistryDialog(); return true;
        case "pickInitRegDir": {
            const picked = await rpc("pickAgentDir");
            if (picked && $("#initRegPath")) $("#initRegPath").value = picked;
            return true;
        }
        case "doInitRegistry": {
            const files = await rpc("initTeamRegistry", {
                path: $("#initRegPath").value,
                name: $("#initRegName").value
            });
            dialog.close();
            await load();
            notice(`已初始化仓库模板（${files.length} 个文件）`);
            return true;
        }
        case "openPullRemote": openPullRemoteDialog(value); return true;
        case "quickPullSkill": {
            const info = JSON.parse(value);
            openPullRemoteDialog(info.remoteId);
            if ($("#pullSkills") && info.skill) $("#pullSkills").value = info.skill;
            return true;
        }
        case "rebuildRegistry": {
            await rpc("rebuildRegistry", { repoPath: value });
            lastCIGate = await rpc("runCIGate", { strict: "1", runTests: "1", repoPath: value });
            page = "team"; tab = "ci";
            await load();
            notice(lastCIGate.passed ? "清单已重建，CI 门禁通过" : "清单已重建，已刷新体检结果");
            return true;
        }
        case "doPreviewPull": {
            const wrap = await rpc("previewRegistryPull", {
                remoteId: $("#pullRemoteId").value,
                targetLocation: $("#pullTarget").value,
                skills: $("#pullSkills").value,
                adaptIfNeeded: $("#pullAdapt").checked ? "1" : "0",
                forceOverwrite: $("#pullForce").checked ? "1" : "0"
            });
            showPullPreview(wrap);
            return true;
        }
        case "applyPullPreview": {
            const results = await rpc("applyRegistryPull", { token: pullPreview.token });
            dialog.close();
            setBusyText("拉取完成，正在重新扫描…");
            await load();
            notice(results[0]?.message || "同步完成");
            return true;
        }
        case "initManifest": {
            await rpc("initProjectManifest", {});
            await load();
            notice("已生成 skilldock.manifest.json");
            return true;
        }
        case "previewSyncLock": {
            const wrap = await rpc("previewSyncLock", {});
            showPullPreview(wrap);
            return true;
        }
        case "openPolicyEditor": await openPolicyEditorDialog(); return true;
        case "savePolicyYAML": {
            await rpc("savePolicyYAML", { yaml: $("#policyYAML").value });
            dialog.close();
            await load();
            notice("已保存并应用 policy.yaml");
            return true;
        }
        case "runCIGate": {
            lastCIGate = await rpc("runCIGate", { strict: "1", runTests: "1" });
            page = "team"; tab = "ci";
            await load();
            notice(lastCIGate.passed ? "CI 门禁通过" : "CI 门禁检测到阻断项");
            return true;
        }
        case "probeMCP": {
            lastMCPProbes = await rpc("probeMCP");
            page = "audit"; tab = "mcpServer";
            renderPanel();
            notice(`探测完成 · ${lastMCPProbes.filter(p => p.reachable).length}/${lastMCPProbes.length} 可达`);
            return true;
        }
        case "openAuditConfig": openAuditConfigDialog(); return true;
        case "saveAuditConfig": {
            await rpc("saveAuditConfig", {
                enabled: $("#auditEnabled").checked ? "1" : "0",
                webhookURL: $("#auditURL").value,
                authEnvVar: $("#auditEnv").value
            });
            dialog.close();
            await load();
            notice("已保存审计 Webhook 配置");
            return true;
        }
        case "refreshAudit": {
            await load();
            notice("审计日志已刷新");
            return true;
        }
        default: return false;
    }
}
