#!/usr/bin/env node
/**
 * Pure Node.js (v24) deterministic 1080p@30fps CDP renderer for SkillDock Demo Promo Video.
 * Drives headless Chrome via DevTools WebSocket -> pipes frames to FFmpeg -> muxes soundtrack.wav.
 */
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";

const DEMO_DIR = "/Users/bb/orca/workspaces/基础/工程1/demo";
const FONTS_DIR = "/Users/bb/.claude/skills/ai-teardown/engine/assets/fonts";
const HTML_PATH = path.join(DEMO_DIR, "promo.html");
const AUDIO_PATH = path.join(DEMO_DIR, "soundtrack.wav");
const OUT_MP4 = path.join(DEMO_DIR, "SkillDock-Demo.mp4");
const STILLS_DIR = path.join(DEMO_DIR, "stills");

const FPS = 30;
const DURATION = 52.0;
const TOTAL_FRAMES = Math.round(DURATION * FPS); // 1560 frames

// Keyframe inspection timestamps (peak of each of the 9 acts)
const STILL_TIMES = new Map([
  [Math.round(2.8 * FPS),  "act1_chaos.jpg"],
  [Math.round(7.6 * FPS),  "act2_brand.jpg"],
  [Math.round(13.6 * FPS), "act3_swarm.jpg"],
  [Math.round(20.8 * FPS), "act4_desktop.jpg"],
  [Math.round(26.2 * FPS), "act5_diff.jpg"],
  [Math.round(31.4 * FPS), "act6_matrix.jpg"],
  [Math.round(38.2 * FPS), "act7_rules_mcp.jpg"],
  [Math.round(45.4 * FPS), "act8_rollback_cli.jpg"],
  [Math.round(49.5 * FPS), "act9_finale.jpg"]
]);

const CHROME_CANDIDATES = [
  "/Users/bb/Library/Caches/ms-playwright/chromium_headless_shell-1255/chrome-headless-shell-mac-arm64/chrome-headless-shell",
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
];
const CHROME_BIN = CHROME_CANDIDATES.find(p => fs.existsSync(p));
if (!CHROME_BIN) {
  console.error("No Chromium / Google Chrome executable found.");
  process.exit(1);
}

fs.mkdirSync(STILLS_DIR, { recursive: true });

// 1. Start local HTTP server for promo.html + Geist/NotoSansSC fonts
function startServer() {
  return new Promise(resolve => {
    const server = http.createServer((req, res) => {
      const urlPath = (req.url || "/").split("?")[0];
      if (urlPath === "/" || urlPath === "/promo.html") {
        res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
        fs.createReadStream(HTML_PATH).pipe(res);
        return;
      }
      if (urlPath.startsWith("/fonts/")) {
        const fontName = path.basename(urlPath);
        const fontFile = path.join(FONTS_DIR, fontName);
        if (fs.existsSync(fontFile)) {
          res.writeHead(200, { "Content-Type": "font/ttf", "Cache-Control": "public, max-age=3600" });
          fs.createReadStream(fontFile).pipe(res);
          return;
        }
      }
      res.writeHead(404);
      res.end("Not found");
    });
    server.listen(0, "127.0.0.1", () => {
      resolve({ server, port: server.address().port });
    });
  });
}

// 2. Launch headless Chrome and wait for CDP port
function launchChrome() {
  return new Promise((resolve, reject) => {
    const isShell = CHROME_BIN.includes("headless_shell");
    const args = [
      ...(isShell ? [] : ["--headless=new"]),
      "--remote-debugging-port=0",
      "--window-size=1920,1080",
      "--force-device-scale-factor=1",
      "--hide-scrollbars",
      "--no-first-run",
      "--no-default-browser-check",
      "--disable-background-timer-throttling",
      "--disable-renderer-backgrounding",
      "--disable-gpu-sandbox",
      "--mute-audio",
      "about:blank"
    ];
    const proc = spawn(CHROME_BIN, args, { stdio: ["ignore", "pipe", "pipe"] });
    let stderrBuf = "";
    const timer = setTimeout(() => reject(new Error("Chrome startup timeout:\n" + stderrBuf)), 15000);
    proc.stderr.on("data", chunk => {
      stderrBuf += chunk.toString();
      const m = stderrBuf.match(/DevTools listening on (ws:\/\/127\.0\.0\.1:(\d+)\/[^\s]+)/);
      if (m) {
        clearTimeout(timer);
        resolve({ proc, debugPort: Number(m[2]), browserWs: m[1] });
      }
    });
    proc.on("exit", code => {
      clearTimeout(timer);
      reject(new Error(`Chrome exited early (${code}):\n${stderrBuf}`));
    });
  });
}

// 3. Minimal CDP WebSocket client
function connectCDP(wsUrl) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    let nextId = 1;
    const pending = new Map();
    const listeners = new Map();

    ws.addEventListener("open", () => {
      const client = {
        send(method, params = {}) {
          const id = nextId++;
          return new Promise((res, rej) => {
            pending.set(id, { res, rej, method });
            ws.send(JSON.stringify({ id, method, params }));
          });
        },
        on(event, fn) {
          if (!listeners.has(event)) listeners.set(event, []);
          listeners.get(event).push(fn);
        },
        close() { ws.close(); }
      };
      resolve(client);
    });
    ws.addEventListener("error", err => reject(err));
    ws.addEventListener("message", ev => {
      const msg = JSON.parse(ev.data);
      if (msg.id && pending.has(msg.id)) {
        const { res, rej, method } = pending.get(msg.id);
        pending.delete(msg.id);
        if (msg.error) rej(new Error(`CDP ${method}: ${msg.error.message}`));
        else res(msg.result);
      } else if (msg.method && listeners.has(msg.method)) {
        for (const fn of listeners.get(msg.method)) fn(msg.params);
      }
    });
  });
}

async function getPageWs(debugPort) {
  const res = await fetch(`http://127.0.0.1:${debugPort}/json/list`);
  const list = await res.json();
  const page = list.find(t => t.type === "page");
  if (!page) throw new Error("No page target found in Chrome");
  return page.webSocketDebuggerUrl;
}

async function main() {
  const t0 = Date.now();
  const { server, port } = await startServer();
  const { proc: chrome, debugPort } = await launchChrome();
  let cdp;

  try {
    const pageWs = await getPageWs(debugPort);
    cdp = await connectCDP(pageWs);
    await cdp.send("Page.enable");
    await cdp.send("Runtime.enable");
    await cdp.send("Emulation.setDeviceMetricsOverride", {
      width: 1920,
      height: 1080,
      deviceScaleFactor: 1,
      mobile: false
    });
    await cdp.send("Page.addScriptToEvaluateOnNewDocument", {
      source: "window.__RENDER_MODE__ = true;"
    });

    const loadDone = new Promise(resolve => {
      cdp.on("Page.loadEventFired", resolve);
    });
    await cdp.send("Page.navigate", { url: `http://127.0.0.1:${port}/` });
    await loadDone;

    // Hide browser preview bar and wait for all variable fonts to load
    await cdp.send("Runtime.evaluate", {
      expression: `(async () => {
        document.body.classList.add('render-mode');
        await document.fonts.ready;
        window.__seek(0);
        return [...document.fonts].map(f => f.family + ':' + f.status).slice(0, 6).join(', ');
      })()`,
      awaitPromise: true,
      returnByValue: true
    }).then(r => console.log("Fonts loaded:", r.result.value));

    // Spawn FFmpeg encoder piping JPEG frames + soundtrack.wav
    const ffArgs = [
      "-y", "-loglevel", "error",
      "-f", "image2pipe", "-framerate", String(FPS), "-c:v", "mjpeg", "-i", "pipe:0",
      "-i", AUDIO_PATH,
      "-map", "0:v:0", "-map", "1:a:0",
      "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p",
      "-movflags", "+faststart",
      "-c:a", "aac", "-b:a", "192k", "-shortest",
      OUT_MP4
    ];
    const ff = spawn("ffmpeg", ffArgs, { stdio: ["pipe", "inherit", "inherit"] });
    const ffDone = new Promise((res, rej) => {
      ff.on("exit", code => code === 0 ? res() : rej(new Error(`ffmpeg exited ${code}`)));
    });

    console.log(`Rendering ${TOTAL_FRAMES} frames (1920x1080 @ ${FPS}fps) using ${path.basename(CHROME_BIN)}...`);
    for (let i = 0; i < TOTAL_FRAMES; i++) {
      const sec = i / FPS;
      await cdp.send("Runtime.evaluate", {
        expression: `new Promise(r => { window.__seek(${sec.toFixed(6)}); requestAnimationFrame(() => requestAnimationFrame(r)); })`,
        awaitPromise: true
      });
      const { data } = await cdp.send("Page.captureScreenshot", {
        format: "jpeg",
        quality: 94
      });
      const buf = Buffer.from(data, "base64");
      if (STILL_TIMES.has(i)) {
        fs.writeFileSync(path.join(STILLS_DIR, STILL_TIMES.get(i)), buf);
      }
      if (!ff.stdin.write(buf)) {
        await new Promise(r => ff.stdin.once("drain", r));
      }
      if ((i + 1) % 150 === 0 || i === TOTAL_FRAMES - 1) {
        const pct = (((i + 1) / TOTAL_FRAMES) * 100).toFixed(1);
        const el = ((Date.now() - t0) / 1000).toFixed(1);
        console.log(`  [${pct}%] frame ${i + 1}/${TOTAL_FRAMES} (${sec.toFixed(1)}s) · elapsed ${el}s`);
      }
    }

    ff.stdin.end();
    await ffDone;
    const sizeMB = (fs.statSync(OUT_MP4).size / 1024 / 1024).toFixed(2);
    console.log(`Done! ${OUT_MP4} (${sizeMB} MB) in ${((Date.now() - t0) / 1000).toFixed(1)}s`);
  } finally {
    if (cdp) cdp.close();
    chrome.kill("SIGKILL");
    server.close();
  }
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
