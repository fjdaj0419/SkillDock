#!/usr/bin/env node
/**
 * Render demo/storyboard.html at 2x Retina (3600x2760) to demo/SkillDock-Kimi-Storyboard.png
 */
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";

const DEMO_DIR = "/Users/bb/orca/workspaces/基础/工程1/demo";
const FONTS_DIR = "/Users/bb/.claude/skills/ai-teardown/engine/assets/fonts";
const STILLS_DIR = path.join(DEMO_DIR, "stills");
const HTML_PATH = path.join(DEMO_DIR, "storyboard.html");
const OUT_PNG = path.join(DEMO_DIR, "SkillDock-Kimi-Storyboard.png");

const CHROME_BIN = [
  "/Users/bb/Library/Caches/ms-playwright/chromium_headless_shell-1255/chrome-headless-shell-mac-arm64/chrome-headless-shell",
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
].find(p => fs.existsSync(p));

function startServer() {
  return new Promise(resolve => {
    const server = http.createServer((req, res) => {
      const urlPath = (req.url || "/").split("?")[0];
      if (urlPath === "/") {
        res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
        return fs.createReadStream(HTML_PATH).pipe(res);
      }
      if (urlPath.startsWith("/fonts/")) {
        const f = path.join(FONTS_DIR, path.basename(urlPath));
        if (fs.existsSync(f)) {
          res.writeHead(200, { "Content-Type": "font/ttf" });
          return fs.createReadStream(f).pipe(res);
        }
      }
      if (urlPath.startsWith("/stills/")) {
        const f = path.join(STILLS_DIR, path.basename(urlPath));
        if (fs.existsSync(f)) {
          res.writeHead(200, { "Content-Type": "image/jpeg" });
          return fs.createReadStream(f).pipe(res);
        }
      }
      res.writeHead(404);
      res.end("Not found");
    });
    server.listen(0, "127.0.0.1", () => resolve({ server, port: server.address().port }));
  });
}

function launchChrome() {
  return new Promise((resolve, reject) => {
    const isShell = CHROME_BIN.includes("headless_shell");
    const args = [
      ...(isShell ? [] : ["--headless=new"]),
      "--remote-debugging-port=0",
      "--window-size=1800,1530",
      "--force-device-scale-factor=2",
      "--hide-scrollbars",
      "--disable-gpu-sandbox",
      "about:blank"
    ];
    const proc = spawn(CHROME_BIN, args, { stdio: ["ignore", "pipe", "pipe"] });
    let err = "";
    const timer = setTimeout(() => reject(new Error("Chrome timeout:\n" + err)), 15000);
    proc.stderr.on("data", c => {
      err += c.toString();
      const m = err.match(/DevTools listening on (ws:\/\/127\.0\.0\.1:(\d+)\/[^\s]+)/);
      if (m) { clearTimeout(timer); resolve({ proc, debugPort: Number(m[2]) }); }
    });
  });
}

function connectCDP(wsUrl) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    let id = 1;
    const pending = new Map(), listeners = new Map();
    ws.addEventListener("open", () => resolve({
      send(method, params = {}) {
        const mid = id++;
        return new Promise((res, rej) => {
          pending.set(mid, { res, rej });
          ws.send(JSON.stringify({ id: mid, method, params }));
        });
      },
      on(ev, fn) { (listeners.get(ev) || listeners.set(ev, []).get(ev)).push(fn); },
      close() { ws.close(); }
    }));
    ws.addEventListener("error", reject);
    ws.addEventListener("message", ev => {
      const m = JSON.parse(ev.data);
      if (m.id && pending.has(m.id)) {
        const { res, rej } = pending.get(m.id);
        pending.delete(m.id);
        m.error ? rej(new Error(m.error.message)) : res(m.result);
      } else if (m.method && listeners.has(m.method)) {
        listeners.get(m.method).forEach(fn => fn(m.params));
      }
    });
  });
}

async function main() {
  const { server, port } = await startServer();
  const { proc: chrome, debugPort } = await launchChrome();
  let cdp;
  try {
    const list = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
    cdp = await connectCDP(list.find(t => t.type === "page").webSocketDebuggerUrl);
    await cdp.send("Page.enable");
    await cdp.send("Runtime.enable");
    await cdp.send("Emulation.setDeviceMetricsOverride", {
      width: 1800, height: 1530, deviceScaleFactor: 2, mobile: false
    });
    const loaded = new Promise(r => cdp.on("Page.loadEventFired", r));
    await cdp.send("Page.navigate", { url: `http://127.0.0.1:${port}/` });
    await loaded;
    await cdp.send("Runtime.evaluate", {
      expression: `(async () => {
        await document.fonts.ready;
        await Promise.all([...document.images].map(img => img.complete ? Promise.resolve() : new Promise(r => { img.onload = img.onerror = r; })));
        await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
      })()`,
      awaitPromise: true
    });
    const { data } = await cdp.send("Page.captureScreenshot", { format: "png" });
    fs.writeFileSync(OUT_PNG, Buffer.from(data, "base64"));
    const mb = (fs.statSync(OUT_PNG).size / 1024 / 1024).toFixed(2);
    console.log(`Saved ${OUT_PNG} (${mb} MB)`);
  } finally {
    if (cdp) cdp.close();
    chrome.kill("SIGKILL");
    server.close();
  }
}

main().catch(e => { console.error(e); process.exit(1); });
