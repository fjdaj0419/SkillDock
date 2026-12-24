"use strict";

const dialog = $("#dialog");
let selected, form, preview, errorBack;
const titleFor = entry => at(entry.root)?.title || "外部目录";
const fileLine = path => `<div class="file"><code>${esc(short(path))}</code>
    ${tool("copy","复制完整路径","copyText",path)}${tool("folder","在访达中显示","reveal",path)}</div>`;
const note = text => `<p class="message">${esc(text)}</p>`;
const footer = html => button("取消","close","","flat")+html;
function showDialog(title, html, buttons="", wide=false) {
    errorBack = null;
    dialog.className = wide?"wide":"";
    dialog.innerHTML = `<div class="dialogHeader"><h2>${esc(title)}</h2>${tool("x","关闭","close")}</div>
        <div class="dialogContent">${html}</div>
        <div class="callout" role="alert" hidden></div>
        ${buttons ? `<div class="dialogFooter">${buttons}</div>`:""}`;
    if (!dialog.open) dialog.showModal();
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
    selected = item(name);
    if (!selected) return notice("请重新扫描入口");
    const s = selected;
    const top = `<div class="detailNav">${[["source","安装来源"],["issues","检查结果"],["evidence","兼容性"]].map(([id,text])=>
        `<button class="tab ${section===id?"active":""}" ${command("section",id)}>${text}</button>`).join("")}</div>`;
    let content = "";
    if (section==="source") {
        content = `<div class="flex">${skillArt(name)}<strong>${s.entries.length} 个入口 · ${s.sources} 份源文件</strong>
                ${badge(s.relation,s.sources>1?"purple":"")}<div class="space"></div>
                ${s.sources>1?button("对比文件","compare"):""}</div>`;
        const groups = new Map();
        for (const entry of s.entries) {
            if (!groups.has(entry.real)) groups.set(entry.real,[]);
            groups.get(entry.real).push(entry);
        }
        for (const [real, entries] of groups) {
            const first = entries[0];
            content += `<section class="source">
                <div class="flex"><strong>源文件</strong>
                ${first.version?badge("v"+first.version):""}
                <code class="muted">${esc(first.digest.slice(0,10))}</code>
                <div class="space"></div>${first.digest?button("查看正文","read",first.path,"flat"):""}</div>
                ${fileLine(real)}
                ${first.description?`<p class="desc">${esc(first.description)}</p>`:""}
                ${entries.map(e=>`<div class="entry">
                    <div class="flex">${icon(at(e.root).project?"folder":e.root,16)}
                        <strong>${esc(titleFor(e))}</strong>
                        <span class="muted">${e.link?"软链接":"文件夹"}</span>
                        <div class="space"></div>
                        ${e.link?button("解除链接","unlink",e.path,"flat"):""}
                        ${button("停用","disable",e.path,"flat danger")}
                    </div>
                    ${fileLine(e.path)}
                </div>`).join("")}
            </section>`;
        }
    } else if (section==="issues") {
        content = `<div class="flex">${statusIcon(s)}<strong>${s.issues.length} 项待核对</strong></div>`;
        if (!s.issues.length) content += note("已检查文件头、软链接、可识别的本地引用与声明的命令。");
        for (const i of s.issues) {
            const paths = s.entries.filter(e=>e.issues.some(x=>x.detail===i.detail)).map(e=>short(e.path));
            content += `<div class="source">${badge(i.kind,i.blocking?"red":"amber")}
                <p class="reasonText">${esc(i.detail)}</p>
                <p class="advice">${esc(i.advice)}</p>
                <code class="issuePaths">${esc(paths.join("\n"))}</code></div>`;
        }
    } else {
        const agents = [...scan.agents].sort((a,b)=>Number(b.key===agent)-Number(a.key===agent));
        content = agents.map(a=>{
            const check = s.checks[a.key] || {status:"无入口", loading:"待验证", execution:"待验证", evidence:[]};
            const local = s.entries.filter(e=>check.evidence.includes(e.path));
            return `<section class="source">
                <div class="flex">${icon(a.key,18)}<strong>${esc(a.title)}</strong>${badge(check.status)}
                <div class="space"></div><span class="muted">${time(scan.scanned)}</span></div>
                <div class="levels"><span>实际加载　${check.loading}</span><span>任务执行　${check.execution}</span></div>
                ${check.evidence.map(fileLine).join("") || note("在此 Agent 的扫描目录中未找到入口。")}
                ${local.map(e=>`<div class="facts">
                    ${e.compatibility?note(e.compatibility):""}
                    <p>${esc(titleFor(e))} · ${e.references.length} 个引用 · ${esc(e.commands.join("、") || "未识别到命令依赖")}</p>
                    ${e.issues.length?`<p>${esc([...new Set(e.issues.map(i=>i.kind))].join("、"))}</p>`:""}
                </div>`).join("")}
            </section>`;
        }).join("")+note("按本机目录和文件检查。标记为“共享候选”的条目位于 .agents/skills，请确认目标 Agent 是否默认加载该目录。");
    }
    showDialog(name,top+content,footer(button("分发 Skill","distribute","","blue","plus")),true);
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
    if (!sources.length) throw new Error("当前没有可读取的源文件。");
    if (sources.length>1) sources.unshift(["","请选择源文件"]);
    const roots = scan.locations.map(r=>[r.key,r.title+"　"+short(r.path)]);
    const to = values.target || (at(page)?page:(!external && selected.entries[0].root==="shared"?"claude":"shared"));
    const methods = [["link","共享链接","修改源目录时，各入口一起生效。"],
        ["copy","独立安装","复制完整文件夹，可独立更新。"],
        ["sync","同步副本","备份并替换目标下的同名独立安装。"]];
    form = {external};
    const proposed = values.action || (external?"copy":"link");
    showDialog(external?"导入 Skill":"分发 · "+selected.name,`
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
    return `<div class="flex">${badge(restore?"恢复变更":actions[p.request.action])}<strong>${esc(p.name)}</strong></div>
        ${note(p.details)}
        ${!restore?`<div class="label">操作来源</div>${fileLine(real||p.request.source)}`:""}
        <div class="label">目标 · ${esc(destination)}</div><code class="dest">${esc(short(p.destination))}</code>
        ${impacts?`<div class="label">关联入口</div>${impacts}`:""}
        ${!restore?note(p.previous==="absent"?"可在操作记录中移除新增入口。":"目标会先备份到本机，可从操作记录恢复。"):""}
        ${p.warnings.length?`<div class="message warning">${esc(p.warnings.join("\n"))}</div>`:""}`;
};
async function planChange(action,source,target="") {
    if (!source) throw new Error("请选择要使用的版本。");
    preview = await rpc("preview",{action,source,target});
    const p = preview.plan;
    const back = ["copy","sync","link"].includes(action) ? button("上一步","back") : "";
    showDialog("变更预览",changeDetails(p),footer(back+button("确认"+actions[p.request.action],"apply","","blue")));
}

function showRecord(record) {
    const p = record.plan;
    const revert = ["applied","pending","restoring"].includes(record.state);
    showDialog("操作记录",changeDetails(p) + note(record.message) +
        `<div class="label">操作时间</div><p>${new Date(record.date).toLocaleString("zh-CN")}</p>
        ${record.restored?note("已于 "+new Date(record.restored).toLocaleString("zh-CN")+" 恢复"):""}
        <div class="label">本机记录与快照</div>${fileLine(data.store+"/Transactions/"+record.id)}`,
        button("关闭","close")+(revert ? button("预览恢复","restore",record.id,"blue") : ""));
}

function scope() {
    showDialog("扫描范围",`<strong>本机用户目录</strong>${scan.locations.filter(r=>!r.project).map(r=>fileLine(r.path)).join("")}
        <div class="sectionHead"><h3>项目目录</h3></div>
        ${scan.project?fileLine(scan.project):note("选择项目后，一并扫描项目内的 .agents/skills 及各已接入 Agent 的项目级目录。")}`,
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
        <label class="field">用户级 Skills 目录 *
            <div class="inputRow">
                <input type="text" id="agentPath" value="${esc(rawUser)}" placeholder="~/.myagent/skills 或绝对路径">
                ${button("选择目录","pickAgentDir","","sm","folder")}
            </div>
            <small class="hint">可填写尚不存在的目录，分发 Skill 时会自动创建。</small>
        </label>
        <label class="field">项目级相对路径（选填）
            <input type="text" id="agentProject" value="${esc(existing?.projectPath || "")}" placeholder="例如：.myagent/skills">
        </label>
        <label class="field">CLI 命令名或路径（选填）
            <input type="text" id="agentBin" value="${esc(existing?.executable ? short(existing.executable) : "")}" placeholder="例如：myagent">
        </label>
        <label class="field">配置文件路径（选填）
            <input type="text" id="agentConfig" value="${esc(rawConfig)}" placeholder="例如：~/.myagent/config.json">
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
        await load();
        notice(record.message);
    } catch (error) {
        await load();
        throw error;
    }
}

function handleDialog(action, value, element) {
    return task(async()=>{
        switch(action) {
            case "detail": return openDetails(value);
            case "issues": case "evidence": return openDetails(value,action,element?.dataset.agent);
            case "section": return openDetails(selected.name,value);
            case "scope": return scope();
            case "project":
                if (!await rpc("pickProject")) return;
                dialog.close();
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
                return showDialog(selected.name+" · SKILL.md",`<pre>${esc(markdown)}</pre>`,
                    button("返回来源","section","source"),true);
            }
            case "close": return dialog.close();
            case "copyText":
                await rpc(action,{path:value});
                element.innerHTML = icon("ok",16);
                return setTimeout(()=>element.innerHTML=icon("copy",16),1000);
            case "reveal": return rpc(action,{path:value});
            case "distribute": return distribute("");
            case "preview":
                form.values = {action:$('input[name="method"]:checked').value,
                               source:$("#source").value,target:$("#target").value};
                return planChange(form.values.action,form.values.source,form.values.target);
            case "back": return distribute(form.external,form.values);
            case "record": return showRecord(records.find(r=>r.id===value));
            case "disable": case "unlink": case "restore": return planChange(action,value);
            case "apply": return applyPreview();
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
                await load();
                notice("已接入 " + (agentByKey(value)?.title || value));
                return;
            case "hideAgent":
                await rpc("toggleAgent", { key: value, enabled: "0" });
                await load();
                notice("已隐藏该内置预设");
                return;
            case "removeAgent": return confirmRemoveAgent(value);
            case "doRemoveAgent":
                await rpc("removeAgent", { key: value });
                dialog.close();
                await load();
                notice("已移除自定义 Agent");
                return;
        }
    },action==="apply"?"正在应用变更并复检…":"正在读取…");
}
dialog.addEventListener("change",e=>{
    if (["left","right"].includes(e.target.id)) {
        task(()=>compare(Number($("#left").value),Number($("#right").value)));
    }
});
