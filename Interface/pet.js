"use strict";

// SkillDock Dot-Matrix Pixel Pet (Option B: Cobalt Pixel-Frame + Navy Dot-Matrix Face)
// Features:
// - Default bottom-right floating companion with live SkillDock status bubble
// - Free drag across the entire window with smooth magnetic snapping to any window edge
// - Compact collapsible dock inside the bottom-left sidebar footer (#side .foot)
// - Pure code-driven HiDPI pixel canvas (zero external assets, CSP safe)

(function initSkillDockPet() {
    const STORAGE_KEY = "skilldock.pet.v1";
    const FLOAT_CANVAS_W = 84;
    const FLOAT_CANVAS_H = 84;
    const DOCK_CANVAS_W = 40;
    const DOCK_CANVAS_H = 34;
    const EDGE_MARGIN = 14;
    const SLEEP_TIMEOUT_MS = 90000;
    const ALERT_INTERVAL_MS = 5000;
    const ALERT_FLASH_MS = 3000;

    const defaultPrefs = {
        mode: "float",       // "float" | "docked"
        edge: "bottom",      // "bottom" | "right" | "top" | "left"
        pos: 0.985           // normalized ratio along the edge (bottom-right)
    };

    function loadPrefs() {
        try {
            const raw = localStorage.getItem(STORAGE_KEY);
            if (!raw) return { ...defaultPrefs };
            const parsed = JSON.parse(raw);
            return {
                mode: parsed.mode === "docked" ? "docked" : "float",
                edge: ["bottom", "right", "top", "left"].includes(parsed.edge) ? parsed.edge : "bottom",
                pos: typeof parsed.pos === "number" && isFinite(parsed.pos) ? Math.max(0.04, Math.min(0.96, parsed.pos)) : 0.94
            };
        } catch {
            return { ...defaultPrefs };
        }
    }

    function savePrefs() {
        try { localStorage.setItem(STORAGE_KEY, JSON.stringify(prefs)); } catch {}
        if (typeof window.saveUIPref === "function") {
            window.saveUIPref({ petMode: prefs.mode, petEdge: prefs.edge, petPos: String(prefs.pos) });
        }
    }

    let prefs = loadPrefs();
    let lastInteraction = Date.now();
    let t = 0;
    let blinkTimer = 110;
    let isBlinking = false;
    let pokeTimer = 0;
    let celebrateTimer = 0;
    let isBusy = false;
    let busyMode = "scan"; // "scan" | "sync"
    let alertCount = 0;
    let alertPhaseStart = 0;
    let skillCount = 0;
    let agentCount = 0;
    let statusMessage = "就绪 · 正在等待扫描";
    let statusAction = { page: "library", tab: "all" };
    let bubbleVisible = false;
    let bubbleHideTimer = null;

    // Pointer / drag state
    let mouseClientX = window.innerWidth * 0.8;
    let mouseClientY = window.innerHeight * 0.8;
    let dragging = false;
    let dragMoved = false;
    let dragStartX = 0;
    let dragStartY = 0;
    let dragOriginLeft = 0;
    let dragOriginTop = 0;
    let currentLeft = 0;
    let currentTop = 0;
    let dragVelX = 0;
    let lastDragX = 0;
    let hoveringDockZone = false;

    // DOM elements
    let floatRoot = null;
    let floatCanvas = null;
    let floatCtx = null;
    let bubbleEl = null;
    let bubbleTextEl = null;
    let bubbleDotEl = null;
    let dockDropHintEl = null;
    let dockCanvas = null;
    let dockCtx = null;
    let dockSlotEl = null;
    let rafId = null;

    const sparks = [
        { ox: 0.62, oy: -0.60, s: 1.0, c: "#0044FF", phase: 0.0 },
        { ox: 0.82, oy: -0.78, s: 0.78, c: "#B8CEFF", phase: 1.7 },
        { ox: 0.78, oy: -0.34, s: 0.72, c: "#0D2052", phase: 3.3 }
    ];

    function px(ctx, x, y, w, h, color) {
        ctx.fillStyle = color;
        ctx.fillRect(Math.round(x), Math.round(y), Math.round(w), Math.round(h));
    }

    function currentState() {
        if (dragging) return "drag";
        if (isBusy) return busyMode;
        if (pokeTimer > 0 || celebrateTimer > 0) return "happy";
        if (Date.now() - lastInteraction > SLEEP_TIMEOUT_MS) return "sleep";
        if (alertCount > 0) {
            const cycle = ALERT_INTERVAL_MS + ALERT_FLASH_MS;
            const elapsed = Math.max(0, Date.now() - alertPhaseStart);
            if ((elapsed % cycle) >= ALERT_INTERVAL_MS) return "alert";
        }
        return "idle";
    }

    function computeEdgeCoords(edge, pos) {
        const vw = window.innerWidth;
        const vh = window.innerHeight;
        const w = FLOAT_CANVAS_W;
        const h = FLOAT_CANVAS_H;
        const minX = EDGE_MARGIN;
        const maxX = Math.max(minX, vw - w - EDGE_MARGIN);
        const minY = EDGE_MARGIN + 24; // clear macOS traffic lights / top drag strip
        const maxY = Math.max(minY, vh - h - EDGE_MARGIN);

        if (edge === "bottom") {
            return { left: Math.round(minX + (maxX - minX) * pos), top: maxY };
        }
        if (edge === "top") {
            return { left: Math.round(minX + (maxX - minX) * pos), top: minY };
        }
        if (edge === "left") {
            return { left: minX, top: Math.round(minY + (maxY - minY) * pos) };
        }
        return { left: maxX, top: Math.round(minY + (maxY - minY) * pos) };
    }

    function snapToNearestEdge(left, top) {
        const vw = window.innerWidth;
        const vh = window.innerHeight;
        const w = FLOAT_CANVAS_W;
        const h = FLOAT_CANVAS_H;
        const minX = EDGE_MARGIN;
        const maxX = Math.max(minX, vw - w - EDGE_MARGIN);
        const minY = EDGE_MARGIN + 24;
        const maxY = Math.max(minY, vh - h - EDGE_MARGIN);

        const clampedX = Math.max(minX, Math.min(maxX, left));
        const clampedY = Math.max(minY, Math.min(maxY, top));

        const distBottom = Math.abs(maxY - clampedY);
        const distTop = Math.abs(clampedY - minY);
        const distLeft = Math.abs(clampedX - minX);
        const distRight = Math.abs(maxX - clampedX);

        const minDist = Math.min(distBottom, distTop, distLeft, distRight);
        let edge = "bottom";
        let pos = 0.94;

        if (minDist === distBottom) {
            edge = "bottom";
            pos = maxX > minX ? (clampedX - minX) / (maxX - minX) : 0.94;
        } else if (minDist === distRight) {
            edge = "right";
            pos = maxY > minY ? (clampedY - minY) / (maxY - minY) : 0.92;
        } else if (minDist === distTop) {
            edge = "top";
            pos = maxX > minX ? (clampedX - minX) / (maxX - minX) : 0.94;
        } else {
            edge = "left";
            pos = maxY > minY ? (clampedY - minY) / (maxY - minY) : 0.85;
        }
        return {
            edge,
            pos: Math.max(0.02, Math.min(0.98, pos))
        };
    }

    function applyFloatPosition(animate = false) {
        if (!floatRoot) return;
        const { left, top } = computeEdgeCoords(prefs.edge, prefs.pos);
        currentLeft = left;
        currentTop = top;
        floatRoot.classList.toggle("snapping", animate);
        floatRoot.style.transform = `translate3d(${left}px, ${top}px, 0)`;
        updateBubbleOrientation(left, top);
        if (animate) {
            setTimeout(() => floatRoot && floatRoot.classList.remove("snapping"), 260);
        }
    }

    function updateBubbleOrientation(left, top) {
        if (!floatRoot) return;
        const vw = window.innerWidth;
        const vh = window.innerHeight;
        const isLeftHalf = left + FLOAT_CANVAS_W / 2 < vw * 0.42;
        const isTopZone = top < 120;
        floatRoot.dataset.alignX = isLeftHalf ? "left" : "right";
        floatRoot.dataset.alignY = isTopZone ? "top" : "bottom";
        floatRoot.dataset.edge = prefs.edge;
    }

    function isOverSidebarFoot(clientX, clientY) {
        const side = document.getElementById("side");
        if (!side) return false;
        const rect = side.getBoundingClientRect();
        return clientX >= rect.left && clientX <= rect.right + 24 && clientY >= rect.bottom - 140;
    }

    function showBubble(text, durationMs = 3600) {
        if (text) statusMessage = text;
        if (!bubbleEl || !bubbleTextEl) return;
        bubbleTextEl.textContent = statusMessage;
        bubbleDotEl.classList.toggle("warn", alertCount > 0 && !isBusy);
        bubbleVisible = true;
        bubbleEl.classList.add("show");
        clearTimeout(bubbleHideTimer);
        if (durationMs > 0) {
            bubbleHideTimer = setTimeout(() => {
                bubbleVisible = false;
                if (bubbleEl) bubbleEl.classList.remove("show");
            }, durationMs);
        }
    }

    function setMode(nextMode, animate = true) {
        prefs.mode = nextMode === "docked" ? "docked" : "float";
        savePrefs();
        updateVisibility(animate);
    }

    function resetToBottomRight() {
        prefs.mode = "float";
        prefs.edge = "bottom";
        prefs.pos = 0.98;
        savePrefs();
        updateVisibility(true);
        showBubble("已回到右下角待命", 2200);
    }

    function updateVisibility(animate = false) {
        if (!floatRoot) return;
        const docked = prefs.mode === "docked";
        floatRoot.hidden = docked;
        if (!docked) {
            applyFloatPosition(animate);
        }
        if (dockSlotEl) {
            dockSlotEl.classList.toggle("is-docked", docked);
            dockSlotEl.classList.toggle("is-floating", !docked);
            const label = dockSlotEl.querySelector(".sd-pet-dock-label");
            if (label) {
                label.textContent = docked ? "点我弹出桌宠" : "收纳到左下角";
            }
            const dot = dockSlotEl.querySelector(".sd-pet-dock-badge");
            if (dot) {
                dot.hidden = alertCount <= 0;
                dot.textContent = alertCount > 99 ? "99+" : String(alertCount);
            }
        }
    }

    function ensureFloatDOM() {
        if (floatRoot) return;
        floatRoot = document.createElement("div");
        floatRoot.id = "sd-pet-float";
        floatRoot.className = "sd-pet-float";
        floatRoot.setAttribute("role", "region");
        floatRoot.setAttribute("aria-label", "SkillDock 像素桌宠");
        floatRoot.innerHTML = `
            <button type="button" class="sd-pet-bubble" title="点击查看对应状态">
                <i class="sd-pet-bubble-dot"></i>
                <span class="sd-pet-bubble-text"></span>
            </button>
            <div class="sd-pet-actions" aria-label="桌宠快捷控制">
                <button type="button" class="sd-pet-mini-btn" data-pet-act="dock" title="收纳到左下角侧栏">收纳</button>
                <button type="button" class="sd-pet-mini-btn" data-pet-act="reset" title="回到右下角">归位</button>
            </div>
            <canvas class="sd-pet-canvas" width="${FLOAT_CANVAS_W * 2}" height="${FLOAT_CANVAS_H * 2}" title="拖拽可贴边 · 拖到左下角可收纳 · 点击戳一下"></canvas>
        `;
        document.body.appendChild(floatRoot);

        bubbleEl = floatRoot.querySelector(".sd-pet-bubble");
        bubbleTextEl = floatRoot.querySelector(".sd-pet-bubble-text");
        bubbleDotEl = floatRoot.querySelector(".sd-pet-bubble-dot");
        floatCanvas = floatRoot.querySelector(".sd-pet-canvas");
        floatCtx = floatCanvas.getContext("2d");

        // Drop zone hint shown over sidebar footer while dragging
        dockDropHintEl = document.createElement("div");
        dockDropHintEl.className = "sd-pet-drop-hint";
        dockDropHintEl.textContent = "松手收纳到左下角";
        dockDropHintEl.hidden = true;
        document.body.appendChild(dockDropHintEl);

        bubbleEl.addEventListener("click", (e) => {
            e.stopPropagation();
            lastInteraction = Date.now();
            if (typeof window.go === "function" && statusAction?.page) {
                window.go(statusAction.page, statusAction.tab || "all");
            }
        });

        floatRoot.addEventListener("click", (e) => {
            const actBtn = e.target.closest("[data-pet-act]");
            if (!actBtn) return;
            e.stopPropagation();
            lastInteraction = Date.now();
            const act = actBtn.dataset.petAct;
            if (act === "dock") {
                setMode("docked", false);
            } else if (act === "reset") {
                resetToBottomRight();
            }
        });

        floatCanvas.addEventListener("pointerdown", onFloatPointerDown);
        floatRoot.addEventListener("mouseenter", () => {
            lastInteraction = Date.now();
            if (!dragging) showBubble(null, 0);
        });
        floatRoot.addEventListener("mouseleave", () => {
            if (!dragging && bubbleVisible) {
                clearTimeout(bubbleHideTimer);
                bubbleHideTimer = setTimeout(() => {
                    bubbleVisible = false;
                    if (bubbleEl) bubbleEl.classList.remove("show");
                }, 1400);
            }
        });
    }

    function onFloatPointerDown(e) {
        if (e.button !== 0) return;
        e.preventDefault();
        lastInteraction = Date.now();
        dragging = true;
        dragMoved = false;
        dragStartX = e.clientX;
        dragStartY = e.clientY;
        lastDragX = e.clientX;
        dragOriginLeft = currentLeft;
        dragOriginTop = currentTop;
        dragVelX = 0;
        floatRoot.classList.add("dragging");
        floatRoot.classList.remove("snapping");
        if (bubbleEl) bubbleEl.classList.remove("show");
        floatCanvas.setPointerCapture(e.pointerId);
    }

    function onWindowPointerMove(e) {
        mouseClientX = e.clientX;
        mouseClientY = e.clientY;
        if (!dragging) return;

        const dx = e.clientX - dragStartX;
        const dy = e.clientY - dragStartY;
        if (!dragMoved && Math.hypot(dx, dy) > 4) {
            dragMoved = true;
        }
        dragVelX = (e.clientX - lastDragX) * 0.7 + dragVelX * 0.3;
        lastDragX = e.clientX;

        const vw = window.innerWidth;
        const vh = window.innerHeight;
        currentLeft = Math.max(4, Math.min(vw - FLOAT_CANVAS_W - 4, dragOriginLeft + dx));
        currentTop = Math.max(38, Math.min(vh - FLOAT_CANVAS_H - 4, dragOriginTop + dy));
        floatRoot.style.transform = `translate3d(${Math.round(currentLeft)}px, ${Math.round(currentTop)}px, 0)`;

        hoveringDockZone = isOverSidebarFoot(e.clientX, e.clientY);
        if (dockDropHintEl) {
            dockDropHintEl.hidden = !dragMoved;
            dockDropHintEl.classList.toggle("active", hoveringDockZone);
        }
    }

    function onWindowPointerUp(e) {
        if (!dragging) return;
        dragging = false;
        dragVelX = 0;
        floatRoot.classList.remove("dragging");
        if (dockDropHintEl) {
            dockDropHintEl.hidden = true;
            dockDropHintEl.classList.remove("active");
        }
        try { floatCanvas.releasePointerCapture(e.pointerId); } catch {}

        if (!dragMoved) {
            // Click / poke interaction!
            pokeTimer = 44;
            const quips = alertCount > 0
                ? [`还有 ${alertCount} 项待确认，点气泡直达`, `发现 ${alertCount} 个提醒，要一起看看吗？`]
                : [`${skillCount} 个 Skill 全部整整齐齐`, `已连接 ${agentCount} 个 Agent · 一切正常`, `点我右上角「收纳」可躲进左下角`];
            const pick = quips[Math.floor(Math.random() * quips.length)];
            showBubble(pick, 3000);
            return;
        }

        if (hoveringDockZone) {
            hoveringDockZone = false;
            setMode("docked", false);
            return;
        }

        const snapped = snapToNearestEdge(currentLeft, currentTop);
        prefs.edge = snapped.edge;
        prefs.pos = snapped.pos;
        savePrefs();
        applyFloatPosition(true);
    }

    function mountSidebarDock() {
        const foot = document.querySelector("#side .foot");
        if (!foot) return;
        if (foot.querySelector(".sd-pet-dock")) {
            dockSlotEl = foot.querySelector(".sd-pet-dock");
            dockCanvas = dockSlotEl.querySelector("canvas");
            dockCtx = dockCanvas ? dockCanvas.getContext("2d") : null;
            updateVisibility(false);
            return;
        }

        dockSlotEl = document.createElement("button");
        dockSlotEl.type = "button";
        dockSlotEl.className = "sd-pet-dock";
        dockSlotEl.title = "点击切换像素桌宠（悬浮 / 左下角收纳）";
        dockSlotEl.innerHTML = `
            <canvas class="sd-pet-dock-canvas" width="${DOCK_CANVAS_W * 2}" height="${DOCK_CANVAS_H * 2}" aria-hidden="true"></canvas>
            <span class="sd-pet-dock-label"></span>
            <b class="sd-pet-dock-badge" hidden>0</b>
        `;
        foot.insertBefore(dockSlotEl, foot.firstChild);

        dockCanvas = dockSlotEl.querySelector("canvas");
        dockCtx = dockCanvas.getContext("2d");

        dockSlotEl.addEventListener("click", () => {
            lastInteraction = Date.now();
            if (prefs.mode === "docked") {
                setMode("float", true);
                pokeTimer = 28;
                showBubble(statusMessage, 2800);
            } else {
                setMode("docked", false);
            }
        });

        updateVisibility(false);
    }

    // Core Option B Dot-Matrix Pixel-Frame Renderer
    function drawDotMatrixPet(ctx, cx, cy, size, state, lookX, lookY, rot, compact) {
        ctx.save();
        ctx.translate(Math.round(cx), Math.round(cy));
        if (rot) ctx.rotate(rot);

        const u = Math.max(1.5, size / 16); // 16x16 pixel grid unit
        const sx = state === "sleep" ? 1.06 : (state === "happy" ? 1.04 : (state === "drag" ? 0.94 : 1));
        const sy = state === "sleep" ? 0.88 : (state === "happy" ? 0.96 : (state === "drag" ? 1.08 : 1));
        const w = size * sx;
        const h = size * sy;
        const left = -w / 2;
        const top = -h / 2;

        // 1. Crisp outer stepped outline (adapts to dark theme for sharp contrast)
        const isDark = document.documentElement.dataset.theme === "dark";
        const outlineCol = isDark ? "#7EA7FF" : "#0D2052";
        const bodyCol = isDark ? "#2560FF" : "#0044FF";
        const bevelHi = isDark ? "#5E92FF" : "#336AFF";
        const bevelLo = isDark ? "#1340BF" : "#0033CC";
        px(ctx, left + u, top, w - 2 * u, h, outlineCol);
        px(ctx, left, top + u, w, h - 2 * u, outlineCol);

        // 2. Main electric cobalt body
        px(ctx, left + u, top + u, w - 2 * u, h - 2 * u, bodyCol);

        // 3. Top & left bright cobalt bevel highlight
        px(ctx, left + u, top + u, w - 2 * u, u, bevelHi);
        px(ctx, left + u, top + u, u, h - 2 * u, bevelHi);

        // 4. Bottom & right inner cobalt shade
        px(ctx, left + u, top + h - 2 * u, w - 2 * u, u, bevelLo);
        px(ctx, left + w - 2 * u, top + u, u, h - 2 * u, bevelLo);

        // 5. Stubby pixel feet (dangling slightly when dragged!)
        const footDrop = state === "drag" ? Math.sin(t * 0.35) * u * 0.55 : 0;
        const footH = Math.max(2, u * 1.45);
        const footW = Math.max(3, u * 2.4);
        // Left foot
        px(ctx, left + u * 2.8, top + h - u * 0.2 + footDrop, footW, footH, outlineCol);
        px(ctx, left + u * 3.2, top + h - u * 0.2 + footDrop, footW - u * 0.8, footH - u * 0.5, bodyCol);
        // Right foot
        px(ctx, left + w - u * 2.8 - footW, top + h - u * 0.2 - footDrop, footW, footH, outlineCol);
        px(ctx, left + w - u * 2.4 - footW, top + h - u * 0.2 - footDrop, footW - u * 0.8, footH - u * 0.5, bodyCol);

        // 6. Recessed deep-navy dot-matrix screen visor (#0D2052)
        const pad = u * 2.6;
        const vw = w - pad * 2;
        const vh = h - pad * 2;
        const vx = left + pad;
        const vy = top + pad;
        px(ctx, vx, vy, vw, vh, "#0D2052");
        // Subtle inner screen glass pixel glint (top-left & bottom-right)
        if (!compact) {
            px(ctx, vx + u * 0.7, vy + u * 0.7, u * 1.3, u * 0.7, "#2449A8");
            px(ctx, vx + u * 0.7, vy + u * 0.7, u * 0.7, u * 1.3, "#2449A8");
            px(ctx, vx + vw - u * 1.6, vy + vh - u * 1.4, u * 0.9, u * 0.7, "#1A3782");
        }

        // 7. Expressive dot-matrix face inside visor
        const lx = Math.max(-1, Math.min(1, lookX)) * u * (compact ? 0.7 : 1.15);
        const ly = Math.max(-1, Math.min(1, lookY)) * u * (compact ? 0.5 : 0.8);
        const eyeGap = vw * 0.24;
        const ey = vy + vh * 0.5 + ly;
        const ew = Math.max(2, u * 1.5);
        const eh = Math.max(3, u * 2.9);

        if (state === "scan") {
            // Horizontal dot-matrix scanner band
            const bandY = vy + vh * 0.5 - u * 1.2 + Math.sin(t * 0.14) * u * 1.1;
            px(ctx, vx + u * 0.5, bandY, vw - u, u * 2.2, "rgba(51,106,255,0.35)");
            for (let i = 0; i < 7; i++) {
                const bx = vx + u * 0.8 + i * ((vw - u * 1.6) / 7);
                const pulse = Math.sin(t * 0.25 - i * 0.85);
                const col = pulse > 0.35 ? "#FFFFFF" : (pulse > -0.25 ? "#B8CEFF" : "#336AFF");
                px(ctx, bx, bandY + u * 0.5, u * 1.1, u * 1.1, col);
            }
        } else if (state === "sync") {
            // Twin animated circular pixel loading rings
            const r = u * 1.5;
            const step = Math.floor(t / 5) % 8;
            const ringPts = [
                [0, -1], [0.7, -0.7], [1, 0], [0.7, 0.7],
                [0, 1], [-0.7, 0.7], [-1, 0], [-0.7, -0.7]
            ];
            for (const side of [-1, 1]) {
                const rcx = side * eyeGap;
                ringPts.forEach(([dx, dy], idx) => {
                    const active = (idx === step) || (idx === (step + 1) % 8);
                    const col = active ? "#FFFFFF" : "#336AFF";
                    px(ctx, rcx + dx * r - u * 0.4, ey + dy * r - u * 0.4, u * 0.85, u * 0.85, col);
                });
            }
        } else if (state === "alert") {
            // Brief crisp pixel exclamation mark "!" flash
            const exW = Math.max(2, u * 1.6);
            px(ctx, -exW / 2 + lx * 0.3, vy + vh * 0.16, exW, vh * 0.42, "#FFFFFF");
            px(ctx, -exW / 2 + lx * 0.3, vy + vh * 0.67, exW, u * 1.5, "#FFFFFF");
            px(ctx, -vw * 0.34, ey - u * 0.5, u * 0.9, u * 1.2, "#336AFF");
            px(ctx, vw * 0.34 - u * 0.9, ey - u * 0.5, u * 0.9, u * 1.2, "#336AFF");
        } else if (state === "happy") {
            // Pixel "^ ^" happy arches
            for (const side of [-1, 1]) {
                const ex = side * eyeGap;
                px(ctx, ex - u * 0.6, ey - u * 1.0, u * 1.2, u * 0.9, "#FFFFFF");
                px(ctx, ex - u * 1.5, ey - u * 0.1, u * 0.9, u * 0.9, "#FFFFFF");
                px(ctx, ex + u * 0.6, ey - u * 0.1, u * 0.9, u * 0.9, "#FFFFFF");
            }
        } else if (state === "sleep") {
            // Dimmed horizontal ice-blue closed eye lines
            const sw = u * 2.2;
            const sh = Math.max(1.5, u * 0.85);
            px(ctx, -eyeGap - sw / 2, ey + u * 0.5, sw, sh, "#B8CEFF");
            px(ctx, eyeGap - sw / 2, ey + u * 0.5, sw, sh, "#B8CEFF");
        } else if (state === "drag") {
            // Surprised wide pixel eyes when picked up
            const dw = Math.max(2, u * 1.9);
            const dh = Math.max(2, u * 1.9);
            px(ctx, -eyeGap - dw / 2, ey - dh / 2, dw, dh, "#FFFFFF");
            px(ctx, eyeGap - dw / 2, ey - dh / 2, dw, dh, "#FFFFFF");
        } else {
            // Default IDLE: crisp Grok-Bot vertical white pixel eyes with natural blink
            const hNow = isBlinking ? Math.max(1.5, u * 0.75) : eh;
            const yNow = isBlinking ? ey + u * 0.4 : ey - hNow / 2;
            px(ctx, -eyeGap - ew / 2 + lx, yNow, ew, hNow, "#FFFFFF");
            px(ctx, eyeGap - ew / 2 + lx, yNow, ew, hNow, "#FFFFFF");
        }

        ctx.restore();
    }

    let lastFrameTime = 0;
    function renderFrame(now = 0) {
        if (document.hidden) {
            rafId = requestAnimationFrame(renderFrame);
            return;
        }
        const stateNow = currentState();
        const minInterval = (stateNow === "sleep" || (stateNow === "idle" && !dragging && !hoveringDockZone)) ? 66 : 16;
        if (lastFrameTime && (now - lastFrameTime) < minInterval) {
            rafId = requestAnimationFrame(renderFrame);
            return;
        }
        lastFrameTime = now;
        t += minInterval > 30 ? 2 : 1;
        if (pokeTimer > 0) pokeTimer -= 1;
        if (celebrateTimer > 0) celebrateTimer -= 1;

        blinkTimer -= 1;
        if (blinkTimer <= 0) {
            if (!isBlinking) {
                isBlinking = true;
                blinkTimer = 7;
            } else {
                isBlinking = false;
                blinkTimer = 115 + Math.floor(Math.random() * 110);
            }
        }

        const state = currentState();

        // Render Floating Pet
        if (floatCtx && floatRoot && !floatRoot.hidden) {
            const ctx = floatCtx;
            ctx.save();
            ctx.scale(2, 2);
            ctx.clearRect(0, 0, FLOAT_CANVAS_W, FLOAT_CANVAS_H);

            const cx = FLOAT_CANVAS_W / 2;
            const groundY = FLOAT_CANVAS_H - 9;
            const size = 48;

            // Compute cursor look vector relative to floating pet center
            const petScreenX = currentLeft + FLOAT_CANVAS_W / 2;
            const petScreenY = currentTop + FLOAT_CANVAS_H / 2;
            const lookX = Math.max(-1, Math.min(1, (mouseClientX - petScreenX) / 220));
            const lookY = Math.max(-1, Math.min(1, (mouseClientY - petScreenY) / 180));

            let bobY = Math.sin(t * 0.065) * 2.8;
            let rot = 0;
            if (state === "sleep") {
                bobY = 3.5 + Math.sin(t * 0.035) * 0.8;
            } else if (state === "happy") {
                bobY = -Math.abs(Math.sin(t * 0.24)) * 10;
            } else if (state === "drag") {
                bobY = -5;
                rot = Math.max(-0.24, Math.min(0.24, dragVelX * 0.015));
            } else if (state === "alert") {
                bobY = Math.sin(t * 0.12) * 1.5;
                rot = Math.sin(t * 0.14) * 0.035;
            } else if (state === "sync") {
                bobY = Math.sin(t * 0.16) * 3.2;
            }

            // Crisp flat pixel ground shadow
            if (state !== "drag") {
                const isDark = document.documentElement.dataset.theme === "dark";
                const sScale = Math.max(0.55, 1 - Math.max(0, -bobY) / 24);
                const sw = 38 * sScale;
                px(ctx, cx - sw / 2, groundY, sw, 3, isDark ? "#1B3368" : "#DCE7FF");
                px(ctx, cx - sw * 0.35, groundY + 1, sw * 0.7, 2, isDark ? "#284B96" : "#C6D9FF");
            }

            const bodyY = groundY - size * 0.56 + bobY;
            drawDotMatrixPet(ctx, cx, bodyY, size, state, lookX, lookY, rot, false);

            // Detached floating SkillDock pixel sparks
            if (state !== "sleep") {
                const count = state === "happy" ? 3 : 2;
                for (let i = 0; i < count; i++) {
                    const sp = sparks[i];
                    const sx = cx + sp.ox * size * 0.85 + Math.cos(t * 0.06 + sp.phase) * 2;
                    const sy = bodyY + sp.oy * size * 0.85 + Math.sin(t * 0.08 + sp.phase) * 3;
                    const ps = Math.max(3, Math.round(sp.s * 4.5));
                    px(ctx, sx, sy, ps, ps, sp.c);
                }
            }

            // Happy pixel checkmark sparkle
            if (state === "happy") {
                const kx = cx + 22;
                const ky = bodyY - 26 + Math.sin(t * 0.2) * 2;
                px(ctx, kx, ky + 4, 3, 3, "#B8CEFF");
                px(ctx, kx + 3, ky + 7, 3, 3, "#0044FF");
                px(ctx, kx + 6, ky + 4, 3, 3, "#0044FF");
                px(ctx, kx + 9, ky + 1, 3, 3, "#336AFF");
            }

            // Sleeping floating pixel "Z"
            if (state === "sleep") {
                const phase = (t % 90) / 90;
                const zx = cx + 18 + phase * 10;
                const zy = bodyY - 18 - phase * 14;
                ctx.globalAlpha = Math.sin(phase * Math.PI);
                px(ctx, zx, zy, 6, 2, "#0D2052");
                px(ctx, zx + 2, zy + 2, 2, 2, "#0D2052");
                px(ctx, zx, zy + 4, 6, 2, "#0D2052");
                ctx.globalAlpha = 1;
            }

            ctx.restore();
        }

        // Render Docked Sidebar Mini-Pet (always alive inside sidebar foot button!)
        if (dockCtx && dockCanvas) {
            const ctx = dockCtx;
            ctx.save();
            ctx.scale(2, 2);
            ctx.clearRect(0, 0, DOCK_CANVAS_W, DOCK_CANVAS_H);

            const dockState = prefs.mode === "docked" ? state : "idle";
            const miniBob = prefs.mode === "docked" ? Math.sin(t * 0.065) * 1.2 : 0;
            const miniLookX = prefs.mode === "docked" ? Math.max(-1, Math.min(1, (mouseClientX - 90) / 260)) : 0;
            const miniLookY = prefs.mode === "docked" ? Math.max(-1, Math.min(1, (mouseClientY - (window.innerHeight - 60)) / 220)) : 0;
            drawDotMatrixPet(ctx, DOCK_CANVAS_W / 2, DOCK_CANVAS_H / 2 + 1 + miniBob, 24, dockState, miniLookX, miniLookY, 0, true);
            ctx.restore();
        }

        rafId = requestAnimationFrame(renderFrame);
    }

    function syncFromScan(scanData, busyFlag) {
        if (typeof busyFlag === "boolean") isBusy = busyFlag;
        if (scanData) {
            skillCount = (scanData.skills || []).length;
            agentCount = (scanData.agents || []).length;
            const conflicts = (scanData.conflicts || []).length;
            const issues = (scanData.skills || []).filter(s => (s.issues || []).length).length;
            const drifted = (scanData.lockfile?.driftedCount || 0) + (scanData.lockfile?.missingCount || 0);
            const prevAlertCount = alertCount;
            alertCount = conflicts + issues;
            if (alertCount > 0 && prevAlertCount === 0) {
                alertPhaseStart = Date.now();
            } else if (alertCount === 0) {
                alertPhaseStart = 0;
            }

            if (alertCount > 0) {
                statusMessage = `诊断与冲突 · ${alertCount} 项待确认`;
                statusAction = { page: "health", tab: conflicts > 0 ? "conflicts" : "all" };
            } else if (drifted > 0) {
                statusMessage = `版本锁定 · ${drifted} 项有改动`;
                statusAction = { page: "locks", tab: "all" };
            } else {
                statusMessage = `${skillCount} 个 Skill 就绪 · ${agentCount} 个 Agent`;
                statusAction = { page: "library", tab: "all" };
            }
        }
        mountSidebarDock();
        updateVisibility(false);
        if (bubbleEl && bubbleVisible) {
            bubbleTextEl.textContent = statusMessage;
            bubbleDotEl.classList.toggle("warn", alertCount > 0 && !isBusy);
        }
    }

    function setBusyState(flag, text = "") {
        isBusy = Boolean(flag);
        lastInteraction = Date.now();
        if (isBusy) {
            busyMode = /同步|修复|写入|锁定|应用|更新/.test(text) ? "sync" : "scan";
            if (prefs.mode === "float") showBubble(text || "正在处理…", 0);
        } else {
            celebrateTimer = 42;
            if (prefs.mode === "float") showBubble(statusMessage, 3200);
        }
    }

    function boot() {
        ensureFloatDOM();
        mountSidebarDock();
        updateVisibility(false);

        window.addEventListener("pointermove", onWindowPointerMove);
        window.addEventListener("pointerup", onWindowPointerUp);
        window.addEventListener("pointercancel", onWindowPointerUp);
        window.addEventListener("resize", () => {
            if (prefs.mode === "float" && !dragging) applyFloatPosition(false);
        });
        window.addEventListener("keydown", () => { lastInteraction = Date.now(); });

        if (!rafId) renderFrame();
    }

    window.SkillDockPet = {
        sync: syncFromScan,
        setBusy: setBusyState,
        applyRemotePrefs: (p) => {
            if (!p) return;
            if (p.petMode === "docked" || p.petMode === "float") prefs.mode = p.petMode;
            if (["bottom", "right", "top", "left"].includes(p.petEdge)) prefs.edge = p.petEdge;
            if (typeof p.petPos === "number" && isFinite(p.petPos)) prefs.pos = Math.max(0.04, Math.min(0.96, p.petPos));
            try { localStorage.setItem(STORAGE_KEY, JSON.stringify(prefs)); } catch {}
            updateVisibility(false);
        },
        dock: () => setMode("docked", false),
        undock: () => setMode("float", true),
        reset: resetToBottomRight
    };

    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", boot);
    } else {
        boot();
    }
})();
