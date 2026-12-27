// Le librerie dai CDN, in tutte le pagine (web/ e ricerca/).
//
//   node web/test-pagine.js
//
// - supabase-js con la versione intera, la stessa ovunque (2.45.4): con «@2» il
//   CDN dà l'ultima 2.x, che può cambiare sotto i piedi da un giorno all'altro.
// - Gli script caricati a richiesta (jsPDF, xlsx) col controllo integrity
//   (SRI): se il file sul CDN cambia, il browser non lo esegue.
// - Lo stesso per i <script> e i <link> dal CDN scritti nelle pagine (supabase-js,
//   Bulma): supabase-js vede la sessione, un file cambiato leggerebbe tutti i dati.

const assert = require("assert");
const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..");
const file = [
  ...fs.readdirSync(__dirname).filter((f) => /\.(html|js)$/.test(f)).map((f) => path.join(__dirname, f)),
  ...fs.readdirSync(path.join(root, "ricerca")).filter((f) => /\.(html|js)$/.test(f)).map((f) => path.join(root, "ricerca", f)),
].filter((f) => !/test-/.test(path.basename(f)));

const wrongOnes = [];
for (const f of file) {
  const text = fs.readFileSync(f, "utf8");
  const nome = path.relative(root, f);
  for (const [url] of text.matchAll(/https:\/\/cdn\.jsdelivr\.net\/npm\/@supabase\/supabase-js@[^"'\s)]*/g)) {
    if (!url.includes("@2.45.4/")) wrongOnes.push(`${nome}: ${url}`);
  }
  for (const [tag] of text.matchAll(/<(?:script|link)\b[^>]*(?:src|href)="https:\/\/cdn\.jsdelivr\.net\/[^"]+"[^>]*>/g)) {
    if (!/\bintegrity="sha384-[A-Za-z0-9+/=]+"/.test(tag) || !/crossorigin="anonymous"/.test(tag)) wrongOnes.push(`${nome}: ${tag} senza integrity`);
  }
  // Script a richiesta: l'url in una stringa, accanto a un integrity.
  for (const m of text.matchAll(/["'](https:\/\/cdn\.jsdelivr\.net\/npm\/(jspdf|xlsx-js-style)@[^"']+)["']/g)) {
    const around = text.slice(Math.max(0, m.index - 300), m.index + m[0].length + 300);
    if (!/integrity|sha384-/.test(around)) wrongOnes.push(`${nome}: ${m[1]} senza integrity`);
  }
}
assert.deepStrictEqual(wrongOnes, [], "librerie dal CDN:\n  " + wrongOnes.join("\n  "));

// Regola del sito (3/11): ogni elenco che si riempie all'apertura parte da «Caricamento…», mai vuoto o con «Nessun…»;
// e tutte le richieste al database passano da fetchWithWaiting(), che mostra la scritta quando durano.
const LISTS = {
  "web/social.html": ["elencoPost", "riassuntoSponsor", "riassuntoContatti", "riassuntoGiorni"],
  "web/admin.html": ["displayArea"],
  "web/riepilogo.html": ["tTess", "tPresc", "tAbb", "tCorsi"],
  "web/gestione.html": ["storicoPermessi", "tabellaPermessi"],
  "web/assicurazione.html": ["tipi", "elencoDa", "elencoListe"],
  "web/bilancio.html": ["elencoMovimenti"],
  "web/elenco.html": ["elencoSoci"],
  "web/stagione.html": ["tabellaStagioni", "tabellaChiuse"],
  "web/impostazioni.html": ["tabellaPrezzi", "tabellaAssicurazioni", "tabellaPartenze"],
  "web/utenti.html": ["tabellaUtenti"],
  "web/fogli.html": ["configurazioni"],
  "web/stampe.html": ["contenutoFogli"],
};
for (const [page, ids] of Object.entries(LISTS)) {
  const text = fs.readFileSync(path.join(root, page), "utf8");
  for (const id of ids) assert.ok(new RegExp(`id="${id}"[^>]*>(?:\\s*<[^>]+>)*\\s*Caricamento…`).test(text), `${page}: #${id} non parte da «Caricamento…»`);
}
for (const f of ["web/shared.js", "ricerca/comune.js"])
  assert.ok(/fetch: fetchWithWaiting/.test(fs.readFileSync(path.join(root, f), "utf8")), `${f}: le richieste non mostrano «Caricamento…»`);

// Elenco soci (dalla 3.8): una voce del menu in ogni pagina, subito dopo Soci, col suo permesso «elenco»; il
// superadmin lo dà ai ruoli e ne sceglie il nome in Gestione > Ruoli; chi ha solo quello arriva lì.
for (const f of file.filter((x) => /\.html$/.test(x))) {
  const text = fs.readFileSync(f, "utf8");
  if (!text.includes('class="barra-voci"')) continue;
  const nome = path.relative(root, f);
  const soci = text.indexOf('data-permesso="soci"'), elenco = text.search(/<a href="(\.\.\/)?elenco\.html" data-permesso="elenco"/);
  assert.ok(elenco > soci && soci > 0, `${nome}: manca la voce «Elenco soci» (data-permesso="elenco") dopo Soci nel menu`);
  assert.ok(!/data-permesso="pagamenti"/.test(text.slice(soci, elenco)), `${nome}: la voce «Elenco soci» non è subito dopo Soci`);
}
const elencoPage = fs.readFileSync(path.join(root, "web/elenco.html"), "utf8");
assert.ok(/<a href="elenco\.html" data-permesso="elenco" hidden aria-current="page">/.test(elencoPage), "elenco.html: la voce segnata non è Elenco soci");
assert.ok(/requirePermission\("elenco"\)/.test(elencoPage), "elenco.html: non chiede il permesso elenco");
const management = fs.readFileSync(path.join(root, "web/gestione.html"), "utf8");
assert.ok(/\["elenco", "Elenco soci", "[^"]+", true\]/.test(management), "gestione.html: «Elenco soci» manca fra i permessi dei ruoli");
assert.ok(/\["elenco", "Elenco soci"\]/.test(management), "gestione.html: «Elenco soci» manca fra i nomi della barra");
assert.ok(/\["soci", "index\.html"\],\s*\["elenco", "elenco\.html"\]/.test(fs.readFileSync(path.join(root, "web/shared.js"), "utf8")),
  "shared.js: chi ha solo elenco non ha una pagina di arrivo");

// Bot Telegram (dalla 3.16): una voce in fondo al gruppo Gestione di ogni pagina col menu, che vede solo chi ha
// «gestione», cioè il superadmin; la pagina rimanda altrove chiunque altro.
for (const f of file.filter((x) => /\.html$/.test(x))) {
  const text = fs.readFileSync(f, "utf8");
  if (!text.includes('class="barra-voci"')) continue;
  const gruppo = text.match(/<details class="gruppo" data-permesso="gestione"[^>]*>[\s\S]*?<\/details>/)?.[0] || "";
  assert.ok(/<a href="(\.\.\/)?bot\.html"[^>]*>Bot Telegram<\/a>\s*<\/details>/.test(gruppo),
    `${path.relative(root, f)}: manca la voce «Bot Telegram» in fondo al gruppo Gestione del menu`);
}
// Fogli pullman (dalla 3.39): la sua voce nel gruppo Gestione di ogni pagina, prima di Bot Telegram.
for (const f of file.filter((x) => /\.html$/.test(x))) {
  const text = fs.readFileSync(f, "utf8");
  if (!text.includes('class="barra-voci"')) continue;
  assert.ok(/<a href="(\.\.\/)?fogli\.html"[^>]*>Fogli pullman<\/a>\s*<a href="(\.\.\/)?bot\.html"/.test(text),
    `${path.relative(root, f)}: manca la voce «Fogli pullman» nel gruppo Gestione del menu`);
}
const sheetsPage = fs.readFileSync(path.join(root, "web/fogli.html"), "utf8");
assert.ok(/<a href="fogli\.html" aria-current="page">Fogli pullman<\/a>/.test(sheetsPage), "fogli.html: la voce segnata non è Fogli pullman");
assert.ok(/requirePermission\("gestione"\)/.test(sheetsPage), "fogli.html: non chiede il permesso gestione");

const botPage = fs.readFileSync(path.join(root, "web/bot.html"), "utf8");
assert.ok(/<a href="bot\.html" aria-current="page">Bot Telegram<\/a>/.test(botPage), "bot.html: la voce segnata non è Bot Telegram");
assert.ok(/requirePermission\("gestione"\)/.test(botPage), "bot.html: non chiede il permesso gestione");

// La pagina pubblica dei link (web/link/): si apre senza accesso, quindi niente script e niente risorse di altri siti.
const linkPage = path.join(root, "web/link/index.html");
assert.ok(fs.existsSync(linkPage), "manca web/link/index.html");
const linkText = fs.readFileSync(linkPage, "utf8");
assert.deepStrictEqual([...linkText.matchAll(/<a href="([^"]+)"/g)].map((m) => m[1]), [
  "https://whatsapp.com/channel/0029Vb98yLKIt5s3Y7pk0V2C",
  "https://www.sciclubdonboscoasti.it/gite/",
  "https://www.sciclubdonboscoasti.it/wp-content/uploads/2026/10/Modulo-iscrizione-sci-club-stagione-20262027-file-pdf.pdf",
  "https://www.sciclubdonboscoasti.it/modulistica/",
  "https://www.sciclubdonboscoasti.it/",
  "https://www.instagram.com/sciclubdonbosco_asti/",
  "https://www.facebook.com/profile.php?id=100086153660108",
  "https://www.tiktok.com/@sciclubdonboscoasti",
], "link/index.html: i link non sono quelli del club");
assert.ok(!/<script|src="https?:|<link[^>]+href="https?:/.test(linkText), "link/index.html: carica script o risorse di altri siti");
for (const [, src] of linkText.matchAll(/<img src="([^"]+)"/g))
  assert.ok(fs.existsSync(path.join(root, "web/link", src)), `link/index.html: manca ${src}`);

for (const pagina of ["index.html", "admin.html"]) {
  const html = fs.readFileSync(path.join(__dirname, pagina), "utf8");
  assert.ok(html.includes("MESSAGGIO_METODO_OBBLIGATORIO"), pagina + " deve usare il messaggio condiviso per il metodo obbligatorio");
}

console.log("test-pagine: tutto a posto");
