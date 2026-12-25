"use strict";

// Swiss-editorial cobalt/navy/white pixel-particle palette matching the reference poster.
const skillPalette = {
    "B": "#0044FF", // Primary electric cobalt
    "N": "#0D2052", // Deep architectural navy
    "b": "#336AFF", // Bright cobalt highlight
    "l": "#B8CEFF", // Crisp ice-blue particle
    "i": "#E6EEFF", // Pale structural grid tile
    "W": "#FFFFFF"  // Pure stark white
};

// Crisp pixel-particle "SKILL" wordmark for sidebar, empty states, and AppIcon.
// Floating square particles echo the detached voxel pixels from the reference style.
const skillWordmark = [
    ".B...l......b.............N....",
    "....B..b.B.............B.......",
    "..l.........................b..",
    "BBBB.B..B.BBB.B....B...........",
    "B....B.B...B..B....B.......l...",
    "BBBB.BB....B..B....B...........",
    "...B.B.B...B..B....B...........",
    "BBBB.B..B.BBB.BBBB.BBBB........"
];

// Bold 5x7 monospaced voxel letterforms for the high-res hero sculpture.
const heroLetters = {
    S: [
        "11111",
        "10000",
        "10000",
        "11111",
        "00001",
        "00001",
        "11111"
    ],
    K: [
        "10001",
        "10010",
        "10100",
        "11000",
        "10100",
        "10010",
        "10001"
    ],
    I: [
        "111",
        "010",
        "010",
        "010",
        "010",
        "010",
        "111"
    ],
    L: [
        "1000",
        "1000",
        "1000",
        "1000",
        "1000",
        "1000",
        "1111"
    ]
};

// Tighter geometric logo mark for square Mac Dock icon (two balanced rows: SK / ILL or centered SKILL).
const iconWordmark = [
    "....N...B......l...",
    "..B...l....B.......",
    "BBBB.B..B.B..B..l..",
    "B....B.B..B..B.....",
    "BBBB.BB...B..B.....",
    "...B.B.B..B..B.....",
    "BBBB.B..B.BBBB.BBBB"
];

// Clean 16x16 grid logo mark for tight sidebar header next to "SKILLDOCK".
const miniWordmark = [
    "BBBB.B..B.B.B...B...",
    "B....B.B..B.B...B...",
    "BBBB.BB...B.B...B...",
    "...B.B.B..B.B...B...",
    "BBBB.B..B.B.BBB.BBB."
];

function paint(ctx, rows, palette, x = 0, y = 0, pixel = 1) {
    rows.forEach((row, j) => [...row].forEach((cell, i) => {
        if (!palette[cell]) return;
        ctx.fillStyle = palette[cell];
        ctx.fillRect(x + i * pixel, y + j * pixel, pixel, pixel);
    }));
}

let heroRuntime = null;

function stopLandscape() {
    if (!heroRuntime) return;
    if (heroRuntime.rafId) cancelAnimationFrame(heroRuntime.rafId);
    if (heroRuntime.cleanup) heroRuntime.cleanup();
    heroRuntime = null;
}

function landscape(canvas, options = {}) {
    if (!canvas) {
        stopLandscape();
        return;
    }
    const width = canvas.clientWidth, height = canvas.clientHeight;
    if (!width || !height) return;

    const prevElapsed = heroRuntime ? heroRuntime.elapsed : 0;
    const prevPulses = heroRuntime && options.resize ? heroRuntime.letterPulses : [];
    stopLandscape();

    const reducedMotion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const isDark = document.documentElement.dataset.theme === "dark";
    const dpr = Math.min(window.devicePixelRatio || 2, 2);
    canvas.width = Math.round(width * dpr);
    canvas.height = Math.round(height * dpr);

    function makeRng(initialSeed) {
        let seed = initialSeed;
        return function random() {
            seed = (seed * 16807) % 2147483647;
            return seed / 2147483647;
        };
    }

    function easeOutBack(t) {
        const c1 = 1.42;
        const c3 = c1 + 1;
        return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2);
    }

    function easeInOutCubic(t) {
        return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
    }

    function hexToRgb(hex) {
        const v = parseInt(hex.slice(1), 16);
        return [(v >> 16) & 255, (v >> 8) & 255, v & 255];
    }

    function mixColor(hexA, hexB, t) {
        const k = Math.max(0, Math.min(1, t));
        const a = hexToRgb(hexA);
        const b = hexToRgb(hexB);
        return `rgb(${Math.round(a[0] + (b[0] - a[0]) * k)},${Math.round(a[1] + (b[1] - a[1]) * k)},${Math.round(a[2] + (b[2] - a[2]) * k)})`;
    }

    // Offscreen static backdrop (pure theme surface + perspective floor & vertical architectural grid).
    const bgCanvas = document.createElement("canvas");
    bgCanvas.width = canvas.width;
    bgCanvas.height = canvas.height;
    const bc = bgCanvas.getContext("2d");
    bc.scale(dpr, dpr);

    const horizon = Math.round(height * 0.62);
    const vpX = Math.round(width * 0.66);

    bc.fillStyle = isDark ? "#0b1429" : "#FFFFFF";
    bc.fillRect(0, 0, width, height);

    bc.save();
    bc.fillStyle = isDark ? "#0f1c3a" : "#F4F7FF";
    bc.fillRect(0, horizon, width, height - horizon);
    bc.strokeStyle = isDark ? "#20386e" : "#CADBFF";
    bc.lineWidth = 0.75;
    bc.beginPath();
    for (let i = -14; i <= 14; i++) {
        const bx = vpX + i * 74;
        bc.moveTo(vpX + i * 18, horizon);
        bc.lineTo(bx, height + 6);
    }
    const rowSteps = [0, 10, 22, 36, 52, 70, 92];
    for (const step of rowSteps) {
        const gy = horizon + step;
        if (gy > height) break;
        bc.moveTo(0, gy);
        bc.lineTo(width, gy);
    }
    bc.stroke();

    bc.strokeStyle = isDark ? "#15264c" : "#EBF1FF";
    bc.lineWidth = 0.65;
    bc.beginPath();
    const gridStart = Math.max(width * 0.45, width - 540);
    for (let gx = Math.floor(gridStart / 20) * 20; gx < width; gx += 20) {
        bc.moveTo(gx, 0);
        bc.lineTo(gx, horizon);
    }
    for (let gy = 20; gy < horizon; gy += 20) {
        bc.moveTo(gridStart, gy);
        bc.lineTo(width, gy);
    }
    bc.stroke();
    bc.restore();

    // Determine voxel size for the hero "SKILL" sculpture so it always fits cleanly.
    const word = ["S", "K", "I", "L", "L"];
    const totalCols = word.reduce((acc, ch) => acc + heroLetters[ch][0].length, 0) + (word.length - 1) * 1.4;
    const cell = Math.max(7, Math.min(10, Math.floor((height - 52) / 8.5)));
    const depth = Math.max(3, Math.round(cell * 0.42));
    const sculptureW = Math.round(totalCols * cell);
    const sculptureH = 7 * cell;
    const originX = Math.round(width - sculptureW - Math.max(32, width * 0.045));
    const originY = Math.round(height - sculptureH - Math.max(30, (height - horizon) * 0.56));
    const minParticleX = width * 0.46;

    const random = makeRng(202612);
    const voxels = [];
    const letterBounds = [];
    let cursorX = originX;
    let globalIdx = 0;

    word.forEach((ch, letterIdx) => {
        const rows = heroLetters[ch];
        const cols = rows[0].length;
        const lx = Math.round(cursorX);
        const lw = cols * cell;
        letterBounds.push({ ch, letterIdx, x: lx, cx: lx + lw * 0.5, w: lw, y: originY, h: sculptureH });

        for (let r = 0; r < rows.length; r++) {
            for (let col = 0; col < cols; col++) {
                if (rows[r][col] !== "1") continue;
                const x = Math.round(cursorX + col * cell);
                const y = Math.round(originY + r * cell);
                const topCorner = r === 0 && (col === 0 || col === cols - 1);
                const dissolved = topCorner && random() < 0.34;
                let face = "#0044FF";
                if (!dissolved) {
                    const roll = random();
                    face = (r === rows.length - 1 && roll > 0.72) ? "#0D2052" :
                           (roll > 0.93 ? "#1E5CFF" : "#0044FF");
                }
                const normX = (x - originX) / Math.max(1, sculptureW);
                const normY = r / (rows.length - 1);
                voxels.push({
                    id: globalIdx++,
                    letterIdx,
                    r,
                    col,
                    bx: x,
                    by: y,
                    normX,
                    normY,
                    dissolved,
                    baseColor: face,
                    dx: 0,
                    dy: 0,
                    vx: 0,
                    vy: 0,
                    socketFlash: 0,
                    wasDisplaced: false,
                    introDelay: letterIdx * 0.075 + (rows.length - 1 - r) * 0.028 + col * 0.012,
                    introDrop: 22 + (globalIdx % 5) * 6,
                    phase: normX * 4.8 + normY * 1.9
                });
            }
        }
        cursorX += (cols + 1.4) * cell;
    });

    // Detached floating pixel particles + signature 5-square cluster.
    const particles = [];
    for (let i = 0; i < 34; i++) {
        const spreadX = originX - 68 + random() * (sculptureW + 78);
        const isLeftBurst = spreadX < originX + sculptureW * 0.42;
        const maxRise = isLeftBurst ? originY + 14 : originY - 2;
        const py = 6 + random() * Math.max(12, maxRise - 6);
        const size = random() > 0.76 ? Math.max(5, Math.round(cell * 0.78)) :
                     (random() > 0.38 ? Math.max(4, Math.round(cell * 0.5)) : 3);
        const kind = random();
        const color = kind > 0.78 ? (isDark ? "#4f84ff" : "#0D2052") : (kind > 0.25 ? "#0044FF" : "#A9C4FF");
        const hollow = kind < 0.14;
        if (spreadX < minParticleX) continue;
        particles.push({
            bx: spreadX,
            by: py,
            ox: 0,
            oy: 0,
            vx: 0,
            vy: 0,
            s: size,
            c: color,
            hollow,
            phaseY: random() * Math.PI * 2,
            phaseX: random() * Math.PI * 2,
            freqY: 0.45 + random() * 0.45,
            freqX: 0.25 + random() * 0.3,
            ampY: 1.8 + random() * 2.8,
            ampX: 0.9 + random() * 1.8,
            isCluster: false
        });
    }
    const markX = originX - 46;
    const markY = Math.max(12, originY - 12);
    for (const [idx, [dx, dy]] of [[0, 0], [1, 0], [0, 1], [2, 1], [2, 2]].entries()) {
        const px = markX + dx * 6;
        if (px < minParticleX) continue;
        particles.push({
            bx: px,
            by: markY + dy * 6,
            ox: 0,
            oy: 0,
            vx: 0,
            vy: 0,
            s: 5,
            c: "#0044FF",
            hollow: false,
            phaseY: 1.1 + idx * 0.25,
            phaseX: 1.1 + idx * 0.15,
            freqY: 0.55,
            freqX: 0.3,
            ampY: 1.6,
            ampX: 0.75,
            isCluster: true
        });
    }

    const doScanIntro = Boolean(options.scanComplete) && !reducedMotion;
    const state = {
        canvas,
        rafId: 0,
        elapsed: prevElapsed,
        lastTs: 0,
        assembling: doScanIntro,
        introTime: doScanIntro ? 0 : 10,
        scanWave: doScanIntro ? { pos: -0.58, speed: 0.95, lastBucket: -1, finished: false } : null,
        labelFlash: 0,
        signalTimer: doScanIntro ? 2.0 : 0.9,
        signals: [],
        letterPulses: prevPulses.slice(),
        plinthGlow: 0,
        sparks: [],
        shockwaves: [],
        pointer: { x: -9999, y: -9999, active: false, overLogo: false, lastSpark: 0 },
        cleanup: null
    };

    const accentHex = isDark ? "#3b75ff" : "#0044FF";
    const socketBase = isDark ? "#3c66c4" : "#A9C4FF";
    const plinthShadow = isDark ? "#172b57" : "#DCE7FF";
    const labelBase = isDark ? "#7b90ba" : "#5F749B";

    function spawnSpark(x, y, opts = {}) {
        if (state.sparks.length > 48) return;
        const colors = ["#0044FF", accentHex, "#A9C4FF", isDark ? "#5a8eff" : "#0D2052"];
        state.sparks.push({
            x,
            y,
            vx: opts.vx ?? (-10 - Math.random() * 16),
            vy: opts.vy ?? (-15 - Math.random() * 18),
            s: opts.s ?? (Math.random() > 0.62 ? 4 : 3),
            c: opts.c ?? colors[Math.floor(Math.random() * colors.length)],
            hollow: opts.hollow ?? (Math.random() < 0.28),
            age: 0,
            life: opts.life ?? (1.0 + Math.random() * 1.0)
        });
    }

    function triggerAgentSignal(burst = 1) {
        const plinthY = originY + sculptureH + depth + 1;
        for (let b = 0; b < burst; b++) {
            const targetLetter = letterBounds[Math.floor(Math.random() * letterBounds.length)];
            const targetX = targetLetter.cx + (Math.random() - 0.5) * targetLetter.w * 0.45;
            const ratio = (targetX - vpX) / Math.max(1, (plinthY - horizon + 24));
            const startY = height + 8;
            const startX = vpX + ratio * (startY - horizon + 24);
            state.signals.push({
                x0: startX,
                y0: startY,
                x1: targetX,
                y1: plinthY,
                age: -b * 0.16,
                dur: 0.72 + Math.random() * 0.22,
                letterIdx: targetLetter.letterIdx,
                hit: false
            });
        }
    }

    function triggerShockwave(cx, cy) {
        state.shockwaves.push({ cx, cy, age: 0, dur: 0.95 });
        for (const v of voxels) {
            if (v.dissolved) continue;
            const dx = (v.bx + cell * 0.5) - cx;
            const dy = (v.by + cell * 0.5) - cy;
            const dist = Math.max(8, Math.hypot(dx, dy));
            const strength = Math.max(0, 1 - dist / 220) * 180;
            v.vx += (dx / dist) * strength;
            v.vy += (dy / dist) * strength - strength * 0.25;
        }
        for (let i = 0; i < 8; i++) {
            spawnSpark(cx + (Math.random() - 0.5) * 34, cy + (Math.random() - 0.5) * 18, {
                vx: (Math.random() - 0.5) * 60,
                vy: -20 - Math.random() * 36
            });
        }
    }

    function drawVoxel(c, x, y, faceColor, lift, glow, alpha) {
        c.save();
        if (alpha < 0.999) c.globalAlpha = Math.max(0, alpha);
        const rx = Math.round(x);
        const ry = Math.round(y);

        if (lift > 1.5) {
            c.fillStyle = isDark
                ? `rgba(0, 0, 0, ${Math.min(0.32, lift * 0.022).toFixed(3)})`
                : `rgba(13, 32, 82, ${Math.min(0.18, lift * 0.012).toFixed(3)})`;
            c.fillRect(rx + depth + Math.round(lift * 0.35), ry + depth + Math.round(lift * 0.45), cell, cell);
        }

        c.fillStyle = glow > 0.35 ? mixColor("#0D2052", "#0030B8", (glow - 0.35) * 0.8) : "#0D2052";
        c.fillRect(rx + cell - 0.2, ry + depth, depth, cell - 0.2);
        c.fillRect(rx + depth, ry + cell - 0.2, cell - 0.2, depth);

        c.fillStyle = glow > 0.2 ? mixColor("#DCE7FF", "#FFFFFF", glow * 0.72) : "#DCE7FF";
        c.beginPath();
        c.moveTo(rx, ry);
        c.lineTo(rx + depth, ry - depth * 0.15);
        c.lineTo(rx + cell + depth, ry - depth * 0.15);
        c.lineTo(rx + cell, ry);
        c.closePath();
        c.fill();

        c.fillStyle = glow > 0.01 ? mixColor(faceColor, "#7AA8FF", glow * 0.68) : faceColor;
        c.fillRect(rx, ry, cell, cell);

        c.strokeStyle = glow > 0.25 ? "rgba(255,255,255,0.6)" : "rgba(255,255,255,0.28)";
        c.lineWidth = 0.65;
        c.strokeRect(rx + 0.35, ry + 0.35, cell - 0.7, cell - 0.7);
        c.restore();
    }

    function drawSocket(c, x, y, flash = 0) {
        c.save();
        c.strokeStyle = flash > 0.05 ? mixColor(socketBase, accentHex, flash) : socketBase;
        c.lineWidth = flash > 0.2 ? 1.2 : 0.9;
        c.strokeRect(Math.round(x) + 0.5, Math.round(y) + 0.5, cell - 1, cell - 1);
        if (flash > 0.18) {
            const pad = 2.2 * flash;
            c.strokeStyle = `rgba(0, 68, 255, ${(flash * 0.65).toFixed(3)})`;
            c.lineWidth = 1;
            c.strokeRect(Math.round(x - pad) + 0.5, Math.round(y - pad) + 0.5, cell - 1 + pad * 2, cell - 1 + pad * 2);
        }
        c.restore();
    }

    const ctx = canvas.getContext("2d");

    function renderFrame(dt) {
        ctx.save();
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

        // 1. Pre-rendered static architectural grid
        ctx.drawImage(bgCanvas, 0, 0, width, height);

        // 2. 01 Scan Complete phase (voxel assembly + left-to-right scan wave)
        if (state.assembling) {
            state.introTime += dt;
            if (state.introTime > 1.25) state.assembling = false;
        }
        if (state.scanWave) {
            state.scanWave.pos += dt * state.scanWave.speed;
            if (state.scanWave.pos > -0.15 && state.scanWave.pos < 1.25) {
                const bucket = Math.floor(state.scanWave.pos * 10);
                if (bucket !== state.scanWave.lastBucket && state.scanWave.pos > 0 && state.scanWave.pos < 1.0) {
                    state.scanWave.lastBucket = bucket;
                    const sx = originX + state.scanWave.pos * sculptureW;
                    spawnSpark(sx, originY - 1, { vx: -11 - Math.random() * 14, vy: -18 - Math.random() * 16 });
                }
                if (state.scanWave.pos > 0.92 && !state.scanWave.finished) {
                    state.scanWave.finished = true;
                    state.plinthGlow = 0.85;
                    state.labelFlash = 1.0;
                }
            }
            if (state.scanWave.pos >= 1.32) state.scanWave = null;
        }

        // 3. 03 Ambient Multi-Agent perspective floor signals
        if (!reducedMotion && !state.assembling) {
            state.signalTimer -= dt;
            if (state.signalTimer <= 0) {
                triggerAgentSignal(Math.random() < 0.32 ? 2 : 1);
                state.signalTimer = 1.15 + Math.random() * 1.15;
            }
        }
        for (let i = state.signals.length - 1; i >= 0; i--) {
            const sig = state.signals[i];
            sig.age += dt;
            if (sig.age < 0) continue;
            const t = sig.age / sig.dur;
            if (t >= 1) {
                if (!sig.hit) {
                    sig.hit = true;
                    state.plinthGlow = Math.min(1, state.plinthGlow + 0.72);
                    state.letterPulses.push({ letterIdx: sig.letterIdx, yNorm: 1.08, speed: 2.35, spawnedTop: false });
                }
                state.signals.splice(i, 1);
                continue;
            }
            const tailT = Math.max(0, t - 0.24);
            const hx = sig.x0 + (sig.x1 - sig.x0) * t;
            const hy = sig.y0 + (sig.y1 - sig.y0) * t;
            const tx = sig.x0 + (sig.x1 - sig.x0) * tailT;
            const ty = sig.y0 + (sig.y1 - sig.y0) * tailT;
            const grad = ctx.createLinearGradient(tx, ty, hx, hy);
            grad.addColorStop(0, "rgba(0, 68, 255, 0)");
            grad.addColorStop(1, isDark ? "rgba(90, 142, 255, 0.92)" : "rgba(0, 68, 255, 0.9)");
            ctx.save();
            ctx.strokeStyle = grad;
            ctx.lineWidth = 1.65;
            ctx.beginPath();
            ctx.moveTo(tx, ty);
            ctx.lineTo(hx, hy);
            ctx.stroke();
            ctx.fillStyle = accentHex;
            ctx.fillRect(Math.round(hx - 2), Math.round(hy - 2), 4, 4);
            ctx.restore();
        }
        for (let i = state.letterPulses.length - 1; i >= 0; i--) {
            const lp = state.letterPulses[i];
            lp.yNorm -= dt * lp.speed;
            if (lp.yNorm < 0.08 && !lp.spawnedTop) {
                lp.spawnedTop = true;
                const lb = letterBounds[lp.letterIdx];
                if (lb) {
                    spawnSpark(lb.cx + (Math.random() - 0.5) * lb.w * 0.55, lb.y - 2, {
                        vx: -10 - Math.random() * 14,
                        vy: -19 - Math.random() * 16,
                        s: Math.random() > 0.55 ? 4 : 3
                    });
                }
            }
            if (lp.yNorm < -0.35) state.letterPulses.splice(i, 1);
        }

        // 4. Blue architectural plinth / shadow plate beneath the wordmark
        state.plinthGlow = Math.max(0, state.plinthGlow - dt * 2.1);
        state.labelFlash = Math.max(0, state.labelFlash - dt * 1.15);
        const plinthProg = state.assembling ? Math.min(1, easeInOutCubic(Math.min(1, state.introTime / 0.52))) : 1;
        const plinthW = Math.round((sculptureW + 18) * plinthProg);
        const plinthY = originY + sculptureH + depth + 1;
        ctx.fillStyle = state.plinthGlow > 0.04 ? mixColor("#0044FF", "#6EA0FF", state.plinthGlow * 0.65) : "#0044FF";
        ctx.fillRect(originX - 8, plinthY, plinthW, 2);
        ctx.fillStyle = plinthShadow;
        ctx.fillRect(originX - 6, plinthY + 2, Math.max(0, plinthW - 4), 4);

        // 5. Render 3D voxel blocks (01 assembly/wave + 03 pulses + 04 magnetic pointer field)
        const elevatedQueue = [];
        for (const v of voxels) {
            v.socketFlash = Math.max(0, v.socketFlash - dt * 2.4);
            if (v.dissolved) {
                drawSocket(ctx, v.bx, v.by, v.socketFlash);
                continue;
            }

            let offX = 0, offY = 0, lift = 0, glow = 0, alpha = 1, showSocket = false;

            if (state.assembling) {
                const localIntro = (state.introTime - v.introDelay) / 0.44;
                if (localIntro < 0) {
                    drawSocket(ctx, v.bx, v.by, 0.14);
                    continue;
                } else if (localIntro < 1) {
                    const e = easeOutBack(localIntro);
                    offY -= (1 - e) * v.introDrop;
                    lift += Math.max(0, (1 - localIntro) * 7.5);
                    alpha = Math.min(1, localIntro * 2.4);
                    glow = Math.max(glow, (1 - localIntro) * 0.42);
                    showSocket = localIntro < 0.72;
                }
            }

            if (state.scanWave && state.scanWave.pos > -0.2) {
                const distW = Math.abs(v.normX - state.scanWave.pos + v.normY * 0.08);
                if (distW < 0.17) {
                    const w = Math.cos((distW / 0.17) * Math.PI * 0.5);
                    const w2 = w * w;
                    offY -= w2 * 3.8;
                    offX -= w2 * 1.0;
                    lift += w2 * 3.6;
                    glow = Math.max(glow, w2 * 0.8);
                }
            }

            for (const lp of state.letterPulses) {
                if (lp.letterIdx !== v.letterIdx) continue;
                const distY = Math.abs(v.normY - lp.yNorm);
                if (distY < 0.32) {
                    const k = Math.cos((distY / 0.32) * Math.PI * 0.5);
                    const k2 = k * k;
                    offY -= k2 * 3.0;
                    lift += k2 * 2.6;
                    glow = Math.max(glow, k2 * 0.88);
                }
            }

            if (!reducedMotion && !state.assembling) {
                offY += Math.sin(state.elapsed * 1.35 + v.phase) * 0.5;
                if (state.pointer.active) {
                    const cx = v.bx + cell * 0.5 + v.dx;
                    const cy = v.by + cell * 0.5 + v.dy;
                    const dx = cx - state.pointer.x;
                    const dy = cy - state.pointer.y;
                    const dist = Math.hypot(dx, dy);
                    const radius = 58;
                    if (dist < radius && dist > 0.1) {
                        const f = Math.pow(1 - dist / radius, 1.7) * 480;
                        v.vx += (dx / dist) * f * dt;
                        v.vy += (dy / dist) * f * dt - 36 * dt;
                    }
                }
                v.vx += (-v.dx * 76 - v.vx * 9.8) * dt;
                v.vy += (-v.dy * 76 - v.vy * 9.8) * dt;
                v.dx += v.vx * dt;
                v.dy += v.vy * dt;

                const disp = Math.hypot(v.dx, v.dy);
                if (disp > 3.0) {
                    v.wasDisplaced = true;
                } else if (v.wasDisplaced && disp < 0.8) {
                    v.wasDisplaced = false;
                    v.socketFlash = 0.72;
                }
                if (disp > 0.2) {
                    offX += v.dx;
                    offY += v.dy;
                    if (disp > 1.7) {
                        showSocket = true;
                        lift += Math.min(11, disp * 0.45);
                        glow = Math.max(glow, Math.min(0.75, disp * 0.032));
                    }
                }
            }

            if (showSocket || v.socketFlash > 0.05) {
                drawSocket(ctx, v.bx, v.by, v.socketFlash);
            }
            if (lift > 2.2) {
                elevatedQueue.push({ x: v.bx + offX, y: v.by + offY, face: v.baseColor, lift, glow, alpha });
            } else {
                drawVoxel(ctx, v.bx + offX, v.by + offY, v.baseColor, lift, glow, alpha);
            }
        }

        elevatedQueue.sort((a, b) => a.lift - b.lift);
        for (const ev of elevatedQueue) {
            drawVoxel(ctx, ev.x, ev.y, ev.face, ev.lift, ev.glow, ev.alpha);
        }

        // 6. Detached rising pixel particles + 5-square cluster
        for (const p of particles) {
            const wx = reducedMotion ? 0 : Math.sin(state.elapsed * p.freqX + p.phaseX) * p.ampX;
            const wy = reducedMotion ? 0 : Math.cos(state.elapsed * p.freqY + p.phaseY) * p.ampY;
            if (!reducedMotion && state.pointer.active) {
                const dx = (p.bx + wx + p.ox) - state.pointer.x;
                const dy = (p.by + wy + p.oy) - state.pointer.y;
                const dist = Math.hypot(dx, dy);
                if (dist < 58 && dist > 0.1) {
                    const f = Math.pow(1 - dist / 58, 2) * 180;
                    p.vx += (dx / dist) * f * dt;
                    p.vy += (dy / dist) * f * dt;
                }
            }
            if (!reducedMotion) {
                p.vx += (-p.ox * 24 - p.vx * 6.5) * dt;
                p.vy += (-p.oy * 24 - p.vy * 6.5) * dt;
                p.ox += p.vx * dt;
                p.oy += p.vy * dt;
            }
            const x = p.bx + wx + p.ox;
            const y = p.by + wy + p.oy;
            const breath = reducedMotion ? 1 : (p.isCluster ? 0.94 : (p.hollow || p.c === "#A9C4FF" ? 0.72 + 0.28 * Math.sin(state.elapsed * 0.9 + p.phaseY) : 0.92));

            ctx.save();
            ctx.globalAlpha = breath;
            if (p.hollow) {
                ctx.strokeStyle = accentHex;
                ctx.lineWidth = 1;
                ctx.strokeRect(Math.round(x) + 0.5, Math.round(y) + 0.5, p.s - 1, p.s - 1);
            } else {
                ctx.fillStyle = p.c;
                ctx.fillRect(Math.round(x), Math.round(y), p.s, p.s);
            }
            ctx.restore();
        }

        // 7. Transient rising sparks
        for (let i = state.sparks.length - 1; i >= 0; i--) {
            const sp = state.sparks[i];
            sp.age += dt;
            if (sp.age >= sp.life) {
                state.sparks.splice(i, 1);
                continue;
            }
            sp.x += sp.vx * dt;
            sp.y += sp.vy * dt;
            sp.vx *= Math.pow(0.45, dt);
            sp.vy *= Math.pow(0.65, dt);
            const t = sp.age / sp.life;
            const alpha = Math.min(1, t / 0.12) * (1 - t);
            if (sp.x < minParticleX || sp.y < 3) continue;
            ctx.save();
            ctx.globalAlpha = alpha * 0.92;
            if (sp.hollow) {
                ctx.strokeStyle = accentHex;
                ctx.lineWidth = 1;
                ctx.strokeRect(Math.round(sp.x) + 0.5, Math.round(sp.y) + 0.5, sp.s - 1, sp.s - 1);
            } else {
                ctx.fillStyle = sp.c;
                ctx.fillRect(Math.round(sp.x), Math.round(sp.y), sp.s, sp.s);
            }
            ctx.restore();
        }

        // 8. Click shockwave architectural frame
        for (let i = state.shockwaves.length - 1; i >= 0; i--) {
            const sw = state.shockwaves[i];
            sw.age += dt;
            if (sw.age >= sw.dur) {
                state.shockwaves.splice(i, 1);
                continue;
            }
            const t = sw.age / sw.dur;
            const rad = t * 130;
            ctx.save();
            ctx.strokeStyle = isDark
                ? `rgba(90, 142, 255, ${((1 - t) * 0.42).toFixed(3)})`
                : `rgba(0, 68, 255, ${((1 - t) * 0.36).toFixed(3)})`;
            ctx.lineWidth = 1.2;
            ctx.strokeRect(Math.round(sw.cx - rad), Math.round(sw.cy - rad * 0.48), Math.round(rad * 2), Math.round(rad * 0.96));
            ctx.restore();
        }

        // 9. Left fade veil, top cobalt bar, and Swiss metadata coordinate tick
        const leftStop = Math.max(width - sculptureW - 140, Math.round(width * 0.5));
        const rightFade = Math.max(leftStop + 56, width - sculptureW - 42);
        const veil = ctx.createLinearGradient(leftStop, 0, rightFade, 0);
        veil.addColorStop(0, isDark ? "rgba(11,20,41,1)" : "rgba(255,255,255,1)");
        veil.addColorStop(1, isDark ? "rgba(11,20,41,0)" : "rgba(255,255,255,0)");
        ctx.fillStyle = veil;
        ctx.fillRect(0, 0, rightFade, height);

        ctx.fillStyle = accentHex;
        ctx.fillRect(0, 0, width, 2);

        ctx.fillStyle = state.labelFlash > 0.04 ? mixColor(labelBase, accentHex, state.labelFlash) : labelBase;
        ctx.font = '500 9px "SF Mono", Menlo, monospace';
        ctx.textAlign = "right";
        ctx.fillText("SKILL / MULTI-AGENT", Math.round(width - 18), Math.round(height - 7));
        ctx.textAlign = "left";
        ctx.restore();
    }

    // Bind 04 pointer & click interactions on the banner container (ignoring left stat buttons).
    const host = canvas.parentElement || canvas;
    function onPointerMove(e) {
        if (e.target && e.target.closest && e.target.closest(".counts button")) {
            state.pointer.active = false;
            state.pointer.overLogo = false;
            return;
        }
        const rect = host.getBoundingClientRect();
        state.pointer.x = e.clientX - rect.left;
        state.pointer.y = e.clientY - rect.top;
        state.pointer.active = true;

        const over =
            state.pointer.x >= originX - 24 &&
            state.pointer.x <= originX + sculptureW + 20 &&
            state.pointer.y >= originY - 26 &&
            state.pointer.y <= originY + sculptureH + 12;
        state.pointer.overLogo = over;

        const now = performance.now();
        if (over && !state.assembling && now - state.pointer.lastSpark > 125) {
            state.pointer.lastSpark = now;
            spawnSpark(state.pointer.x + (Math.random() - 0.5) * 14, state.pointer.y + (Math.random() - 0.5) * 10, {
                vx: -12 - Math.random() * 14,
                vy: -15 - Math.random() * 16,
                s: Math.random() > 0.65 ? 4 : 3,
                life: 0.85 + Math.random() * 0.55
            });
        }
    }

    function onPointerLeave() {
        state.pointer.active = false;
        state.pointer.overLogo = false;
    }

    function onClick(e) {
        if (state.assembling || reducedMotion) return;
        if (e.target && e.target.closest && e.target.closest(".counts button")) return;
        const rect = host.getBoundingClientRect();
        const cx = e.clientX - rect.left;
        const cy = e.clientY - rect.top;
        if (cx >= originX - 36 && cx <= originX + sculptureW + 32) {
            triggerShockwave(cx, cy);
        }
    }

    function onVisibilityChange() {
        if (!document.hidden) state.lastTs = 0;
    }

    if (!reducedMotion) {
        host.addEventListener("pointermove", onPointerMove);
        host.addEventListener("pointerleave", onPointerLeave);
        host.addEventListener("click", onClick);
        document.addEventListener("visibilitychange", onVisibilityChange);
    }

    state.cleanup = () => {
        host.removeEventListener("pointermove", onPointerMove);
        host.removeEventListener("pointerleave", onPointerLeave);
        host.removeEventListener("click", onClick);
        document.removeEventListener("visibilitychange", onVisibilityChange);
    };

    heroRuntime = state;
    renderFrame(0);

    if (reducedMotion) return;

    function tick(ts) {
        if (heroRuntime !== state || !canvas.isConnected) {
            if (heroRuntime === state) stopLandscape();
            return;
        }
        if (!document.hidden) {
            if (!state.lastTs) state.lastTs = ts;
            const dt = Math.min(0.05, (ts - state.lastTs) / 1000);
            state.lastTs = ts;
            state.elapsed += dt;
            renderFrame(dt);
        }
        state.rafId = requestAnimationFrame(tick);
    }

    state.rafId = requestAnimationFrame(tick);
}
