// Quanto ci mettono le pagine a essere pronte, coi dati della copia e una rete simulata. Non è una prova: stampa i
// tempi, da confrontare prima e dopo una modifica. Serve la copia accesa (TIENI=1 bash test-reale/avvia.sh), poi:
//   node test-reale/misura.js [pagina.html ...]        LATENZA=70 (ms per richiesta), DETTAGLI=1 (ogni richiesta)
const { spawn } = require("child_process");
const { mkdtempSync, rmSync } = require("fs");
const { join } = require("path");
const pages = process.argv.slice(2).length ? process.argv.slice(2) : ["index.html", "elenco.html", "admin.html", "riepilogo.html",
  "stampe.html", "assicurazione.html", "stagione.html", "bilancio.html", "social.html", "impostazioni.html", "ricerca/index.html", "ricerca/gite.html"];
const site = `http://127.0.0.1:${process.env.PORTA || 8766}`, latency = Number(process.env.LATENZA || 70);
const profile = mkdtempSync(join(__dirname, ".misura-"));
const port = 9900 + (process.pid % 90);
const chrome = spawn(process.env.CHROME || "google-chrome", ["--headless=new", "--disable-gpu", "--no-sandbox",
  `--remote-debugging-port=${port}`, "--window-size=1280,1000", `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" });
const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));

(async () => {
  let page;
  for (let i = 0; i < 100 && !page; i++) {
    try { page = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((p) => p.type === "page"); } catch { /* Chrome si accende */ }
    if (!page) await wait(100);
  }
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((ok) => { ws.onopen = ok; });
  let n = 0, calls = new Map(), last = 0, start = 0;
  const pending = new Map();
  const send = (method, params = {}) => new Promise((ok) => { pending.set(++n, ok); ws.send(JSON.stringify({ id: n, method, params })); });
  ws.onmessage = ({ data }) => {
    const { id, method, params: p, result } = JSON.parse(data);
    if (id) { pending.get(id)?.(result); pending.delete(id); return; }
    if (method === "Network.requestWillBeSent" && p.request.method !== "OPTIONS") {
      start ||= p.timestamp;
      if (/\/(rest|auth)\/v1\//.test(p.request.url)) calls.set(p.requestId, { url: p.request.url.replace(/^.*\/v1\//, ""), from: p.timestamp });
    }
    if (method === "Network.loadingFinished" && calls.has(p.requestId)) {
      Object.assign(calls.get(p.requestId), { to: p.timestamp, bytes: p.encodedDataLength });
      last = p.timestamp;
    }
  };
  await send("Network.enable"); await send("Page.enable");
  await send("Network.emulateNetworkConditions", { offline: false, latency, downloadThroughput: 2.5e6, uploadThroughput: 1e6 });
  console.log("pagina".padEnd(22), "pronta ms", " richieste", " in fila", "  KB dati");
  for (const name of pages) {
    const rounds = [];
    for (let round = 0; round < 3; round++) {
      calls = new Map(); last = start = 0;
      await send("Page.navigate", { url: `${site}/${name.replace(/([^/]+)$/, "entra-$1")}` });
      for (let quiet = 0; quiet < 8;) { await wait(150); quiet = calls.size && [...calls.values()].every((c) => c.to) ? quiet + 1 : 0; }
      const all = [...calls.values()].sort((a, b) => a.from - b.from);
      // In fila: quante richieste, una dopo l'altra, prima dell'ultima risposta.
      const depth = (c) => 1 + Math.max(0, ...all.filter((x) => x.to <= c.from).map((x) => (x.depth ??= depth(x))));
      rounds.push({ ready: (last - start) * 1000, count: all.length, row: Math.max(...all.map(depth)), kb: all.reduce((t, c) => t + c.bytes, 0) / 1024, all });
    }
    const r = rounds.sort((a, b) => a.ready - b.ready)[1];
    console.log(name.padEnd(22), String(Math.round(r.ready)).padStart(9), String(r.count).padStart(10), String(r.row).padStart(8), r.kb.toFixed(0).padStart(9));
    if (process.env.DETTAGLI) for (const c of r.all) console.log(`   +${Math.round((c.from - r.all[0].from) * 1000)}`.padEnd(9), `${Math.round((c.to - c.from) * 1000)} ms`.padEnd(9), `${(c.bytes / 1024).toFixed(1)} KB`.padEnd(9), decodeURIComponent(c.url).slice(0, 110));
  }
  chrome.kill(); await wait(500); rmSync(profile, { recursive: true, force: true }); process.exit(0);
})();
