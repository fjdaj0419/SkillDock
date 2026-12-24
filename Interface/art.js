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

function landscape(canvas) {
    const width = canvas.clientWidth, height = canvas.clientHeight;
    if (!width || !height) return;
    canvas.width = Math.round(width * 2);
    canvas.height = Math.round(height * 2);
    const c = canvas.getContext("2d");
    c.scale(2, 2);

    let seed = 202612;
    function random() {
        seed = (seed * 16807) % 2147483647;
        return seed / 2147483647;
    }
    function rect(x, y, w, h, color) {
        c.fillStyle = color;
        c.fillRect(Math.round(x), Math.round(y), Math.round(w), Math.round(h));
    }

    // Stark pure white backdrop with subtle top cobalt editorial rule.
    rect(0, 0, width, height, "#FFFFFF");

    // Perspective architectural floor grid inspired directly by the reference image.
    const horizon = Math.round(height * 0.62);
    const vpX = Math.round(width * 0.66);
    c.save();
    c.fillStyle = "#F4F7FF";
    c.fillRect(0, horizon, width, height - horizon);
    c.strokeStyle = "#CADBFF";
    c.lineWidth = 0.75;
    c.beginPath();
    for (let i = -14; i <= 14; i++) {
        const bx = vpX + i * 74;
        c.moveTo(vpX + i * 18, horizon);
        c.lineTo(bx, height + 6);
    }
    const rowSteps = [0, 10, 22, 36, 52, 70, 92];
    for (const step of rowSteps) {
        const gy = horizon + step;
        if (gy > height) break;
        c.moveTo(0, gy);
        c.lineTo(width, gy);
    }
    c.stroke();

    // Very subtle pale vertical architectural backing grid on the right.
    c.strokeStyle = "#EBF1FF";
    c.lineWidth = 0.65;
    c.beginPath();
    const gridStart = Math.max(width * 0.45, width - 540);
    for (let gx = Math.floor(gridStart / 20) * 20; gx < width; gx += 20) {
        c.moveTo(gx, 0);
        c.lineTo(gx, horizon);
    }
    for (let gy = 20; gy < horizon; gy += 20) {
        c.moveTo(gridStart, gy);
        c.lineTo(width, gy);
    }
    c.stroke();
    c.restore();

    // Determine voxel size for the hero "SKILL" sculpture so it always fits cleanly.
    const word = ["S", "K", "I", "L", "L"];
    const totalCols = word.reduce((acc, ch) => acc + heroLetters[ch][0].length, 0) + (word.length - 1) * 1.4;
    const cell = Math.max(7, Math.min(10, Math.floor((height - 52) / 8.5)));
    const depth = Math.max(3, Math.round(cell * 0.42));
    const sculptureW = Math.round(totalCols * cell);
    const sculptureH = 7 * cell;
    const originX = Math.round(width - sculptureW - Math.max(32, width * 0.045));
    const originY = Math.round(height - sculptureH - Math.max(30, (height - horizon) * 0.56));

    // Faint blue architectural plinth / shadow plate beneath the wordmark.
    rect(originX - 8, originY + sculptureH + depth + 1, sculptureW + 18, 2, "#0044FF");
    c.fillStyle = "#DCE7FF";
    c.fillRect(originX - 6, originY + sculptureH + depth + 3, sculptureW + 14, 4);

    // Draw right-to-left extruded 3D crisp voxel blocks for "SKILL".
    let cursorX = originX;
    for (const ch of word) {
        const rows = heroLetters[ch];
        const cols = rows[0].length;
        for (let r = 0; r < rows.length; r++) {
            for (let col = 0; col < cols; col++) {
                if (rows[r][col] !== "1") continue;
                const x = Math.round(cursorX + col * cell);
                const y = Math.round(originY + r * cell);
                // Dissolve a few corner blocks near the top edge into floating pixels.
                const topCorner = r === 0 && (col === 0 || col === cols - 1);
                const dissolve = topCorner && random() < 0.34;

                if (dissolve) {
                    // Wireframe empty socket remaining behind the detached voxel.
                    c.strokeStyle = "#A9C4FF";
                    c.lineWidth = 0.9;
                    c.strokeRect(x + 0.5, y + 0.5, cell - 1, cell - 1);
                    continue;
                }

                // Extruded right side & bottom depth plane (deep architectural navy).
                c.fillStyle = "#0D2052";
                c.fillRect(x + cell - 0.2, y + depth, depth, cell - 0.2);
                c.fillRect(x + depth, y + cell - 0.2, cell - 0.2, depth);

                // Top bevel triangle fill (light crisp ice blue).
                c.fillStyle = "#DCE7FF";
                c.beginPath();
                c.moveTo(x, y);
                c.lineTo(x + depth, y - depth * 0.15);
                c.lineTo(x + cell + depth, y - depth * 0.15);
                c.lineTo(x + cell, y);
                c.closePath();
                c.fill();

                // Front voxel face: mostly pure electric cobalt with occasional navy/ice accents.
                const roll = random();
                const face = (r === rows.length - 1 && roll > 0.72) ? "#0D2052" :
                             (roll > 0.93 ? "#1E5CFF" : "#0044FF");
                rect(x, y, cell, cell, face);

                // Razor-thin inner grid seam between adjacent voxel modules.
                c.strokeStyle = "rgba(255,255,255,0.28)";
                c.lineWidth = 0.65;
                c.strokeRect(x + 0.35, y + 0.35, cell - 0.7, cell - 0.7);
            }
        }
        cursorX += (cols + 1.4) * cell;
    }

    // Detached rising pixel particles drifting upward-left (referencing Image #1).
    const particles = [];
    for (let i = 0; i < 34; i++) {
        const spreadX = originX - 68 + random() * (sculptureW + 78);
        const isLeftBurst = spreadX < originX + sculptureW * 0.42;
        const maxRise = isLeftBurst ? originY + 14 : originY - 2;
        const py = 6 + random() * Math.max(12, maxRise - 6);
        const size = random() > 0.76 ? Math.max(5, Math.round(cell * 0.78)) :
                     (random() > 0.38 ? Math.max(4, Math.round(cell * 0.5)) : 3);
        const kind = random();
        const color = kind > 0.78 ? "#0D2052" : (kind > 0.25 ? "#0044FF" : "#A9C4FF");
        particles.push({ x: spreadX, y: py, s: size, c: color, hollow: kind < 0.14 });
    }
    // Signature tight 5-square cluster echoing the poster mark.
    const markX = originX - 46;
    const markY = Math.max(12, originY - 12);
    for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [2, 1], [2, 2]]) {
        particles.push({ x: markX + dx * 6, y: markY + dy * 6, s: 5, c: "#0044FF", hollow: false });
    }
    for (const p of particles) {
        if (p.x < width * 0.46) continue;
        if (p.hollow) {
            c.strokeStyle = "#0044FF";
            c.lineWidth = 1;
            c.strokeRect(Math.round(p.x) + 0.5, Math.round(p.y) + 0.5, p.s - 1, p.s - 1);
        } else {
            rect(p.x, p.y, p.s, p.s, p.c);
        }
    }

    // Small crisp geometric human-scale vertical tick / baseline marker echoing poster depth.
    const leftStop = Math.max(width - sculptureW - 140, Math.round(width * 0.5));
    const rightFade = Math.max(leftStop + 56, width - sculptureW - 42);
    const veil = c.createLinearGradient(leftStop, 0, rightFade, 0);
    veil.addColorStop(0, "rgba(255,255,255,1)");
    veil.addColorStop(1, "rgba(255,255,255,0)");
    c.fillStyle = veil;
    c.fillRect(0, 0, rightFade, height);

    // Subtle crisp cobalt top bar inside banner.
    rect(0, 0, width, 2, "#0044FF");
    // Tiny Swiss metadata coordinate tick cleanly beneath the plinth bar.
    c.fillStyle = "#5F749B";
    c.font = '500 9px "SF Mono", Menlo, monospace';
    c.textAlign = "right";
    c.fillText("SKILL / MULTI-AGENT", Math.round(width - 18), Math.round(height - 7));
    c.textAlign = "left";
}
