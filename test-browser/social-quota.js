// Social (social.html): la quota in evidenza e i colori di stella e quota (richiesta del 3/12/2026).
// - Il campo «Quota in evidenza accanto al titolo» (price_tag) mette la quota in un cartellino a destra del
//   titolo; la riga «Quota» esce dal testo. Si salva e si rilegge.
// - Il colore del cartellino è quello delle impostazioni (spunta «Colore delle impostazioni», di partenza) o uno
//   scelto nel post (price_color), come per la stella.
// - In Impostazioni › Giorni e colori ogni giorno di gita, e la riga di eventi e weekend, ha anche il colore della
//   stella e quello della quota (trip_days.star_color e price_color; social_settings event_star_color ed
//   event_price_color); si salvano e si usano nei post.
// - Il cartellino cerca da solo un posto libero sul lato destro (e se serve rimpicciolisce fino al 70%); solo
//   se non lo trova la pagina dice con parole sue che copre un testo; un colore di stella o quota su cui la scritta
//   non si legge fa comparire l'avviso delle impostazioni.
const WRITES = [], REQ = [];
const post = (extra) => ({ kind: "gita", event_date: "2026-12-13", title: "Sestriere", subtitle: null, hook: null,
  stops: [["6:30", "Asti"]], prices: [[null, "€ 50"]], show_price: true, facts: [], contacts: [], course: false, published_at: null,
  caption: null, card_stop: null, deadline: null, sponsor_id: null, star_text: "Maestro gratis", price_tag: true, ...extra });
FAKE.risposta = (t, r) => {
  REQ.push([t, r.colonne]);
  const writing = r.filtri.find((f) => ["insert", "update", "upsert", "delete"].includes(f[0]));
  if (writing) { WRITES.push([t, writing[0], writing[1]]); return t === "social_events" ? { id: "P1", ...post({}) } : []; }
  if (t === "trip_days") return [{ weekday: 0, color: "#FCCF02", star_color: "#147A45", price_color: "#B3261E" },
    { weekday: 6, color: "#084C8D", star_color: null, price_color: null }];
  if (t === "social_settings") return [{ key: "event_color", value: "#5B2A86" }, { key: "event_star_color", value: "#7A1FA2" },
    { key: "event_price_color", value: "#FFFFFF" }];
  if (t === "social_events") return r.colonne === "photo" ? [{ photo: null }] : [];
  if (t === "social_contacts") return [{ id: "C1", name: "Cesare", phone: "3485171707", hours: null, is_default: false, position: 0 },
    { id: "C2", name: "Beppe", phone: "3393291015", hours: null, is_default: false, position: 1 },
    { id: "C3", name: "Domenico", phone: "3895794663", hours: null, is_default: false, position: 2 }];
  return [];
};
window.addEventListener("load", () => setTimeout(async () => { try {
  const r = [];
  const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const visible = (id) => !!el(id) && !el(id).closest("[hidden]");
  const tag = () => el("anteprime").querySelector(".cv .cartellino");
  const hex = (rgb) => "#" + String(rgb).match(/\d+/g).slice(0, 3).map((n) => Number(n).toString(16).padStart(2, "0")).join("").toUpperCase();
  const tagColor = () => (tag() ? hex(getComputedStyle(tag()).backgroundColor) : "");
  const starFill = () => el("anteprime").querySelector(".cv .stella.scritta polygon")?.getAttribute("fill");
  const facts = () => el("anteprime").querySelector(".cv .fatti")?.textContent || "";

  // Le impostazioni lette: colonne e valori nei selettori.
  const days = REQ.find(([t]) => t === "trip_days");
  test("colonneGiorni", !!days && /star_color/.test(days[1]) && /price_color/.test(days[1]), days ? days[1] : "non letti");
  test("impostazioni", el("gs0")?.value === "#147a45" && el("gq0")?.value === "#b3261e" && el("gs6")?.value === "#084c8d" && el("gq6")?.value === "#fccf02"
    && el("coloreEventiStella")?.value === "#7a1fa2" && el("coloreEventiQuota")?.value === "#ffffff",
    `${el("gs0")?.value} ${el("gq0")?.value} ${el("gs6")?.value} ${el("gq6")?.value} ${el("coloreEventiStella")?.value} ${el("coloreEventiQuota")?.value}`);

  await doOpen(post({ id: "P1" }));
  await wait(350);
  test("campo", visible("fQuotaTag") && el("fQuotaTag").checked && daForm().price_tag === true, `${visible("fQuotaTag")} ${el("fQuotaTag")?.checked}`);
  test("cartellino", /€ 50/.test(tag()?.textContent || "") && !/Quota/.test(facts()), `${tag()?.textContent} | ${facts()}`);
  test("coloriDomenica", tagColor() === "#B3261E" && starFill() === "#147A45", `${tagColor()} ${starFill()}`);
  test("nonCopre", el("sbordaTutti").hidden, el("sbordaTutti").textContent);
  // La quota a destra del titolo, alla sua altezza.
  const cv = el("anteprime").querySelector(".cv").getBoundingClientRect(), t = tag().getBoundingClientRect();
  const title = el("anteprime").querySelector(".cv .tit").getBoundingClientRect();
  test("posizione", t.left > cv.left + cv.width / 2 && t.bottom > title.top && t.top < title.bottom,
    `cartellino ${Math.round(t.left - cv.left)},${Math.round(t.top - cv.top)} titolo ${Math.round(title.top - cv.top)}-${Math.round(title.bottom - cv.top)}`);

  // Il colore del cartellino scelto nel post.
  test("coloreImpostazioni", el("fQuotaData").checked && el("fQuotaColore").disabled && daForm().price_color === null,
    `${el("fQuotaData").checked} ${el("fQuotaColore").disabled} ${daForm().price_color}`);
  el("fQuotaData").click();
  await wait(250);
  test("selettoreAcceso", !el("fQuotaColore").disabled && el("fQuotaColore").value.toUpperCase() === "#B3261E", el("fQuotaColore").value);
  el("fQuotaColore").value = "#c2410c";
  el("fQuotaColore").dispatchEvent(new Event("input", { bubbles: true }));
  await wait(250);
  test("coloreScelto", tagColor() === "#C2410C" && daForm().price_color === "#C2410C", `${tagColor()} ${daForm().price_color}`);
  const before = WRITES.length;
  await save();
  await wait(250);
  const row = WRITES.slice(before).find(([tb, op]) => tb === "social_events" && (op === "update" || op === "insert"));
  test("salva", !!row && row[2].price_tag === true && row[2].price_color === "#C2410C", row ? JSON.stringify([row[2].price_tag, row[2].price_color]) : "niente");
  const list = REQ.find(([tb, c]) => tb === "social_events" && c && c.startsWith("id,"));
  test("colonne", !!list && /(^|,)price_tag(,|$)/.test(list[1]) && /(^|,)price_color(,|$)/.test(list[1]), list ? list[1].slice(-60) : "");

  // Tolta la spunta, la quota torna nel testo.
  el("fQuotaTag").click();
  await wait(250);
  test("tolta", !tag() && /Quota/.test(facts()) && daForm().price_tag === false, `${!!tag()} ${facts()}`);
  await save();
  await wait(250);

  // Il post del 13/12 (richiesta del 3/12/2026): meta in maiuscolo, tre partenze, tre contatti. Il cartellino si
  // sposta da solo dove non copre nulla (e se serve rimpicciolisce), in tutti i formati: niente avviso.
  const ALL = (fmt) => [...el("anteprime").querySelectorAll(".cv")];
  const lines = (cv) => { const w = document.createTreeWalker(cv.querySelector(".col"), NodeFilter.SHOW_TEXT), rg = document.createRange(), out = [];
    for (let n = w.nextNode(); n; n = w.nextNode()) if (n.textContent.trim()) { rg.selectNodeContents(n); out.push(...rg.getClientRects()); } return out; };
  const hits = (a, b) => a.right > b.left && a.left < b.right && a.bottom > b.top && a.top < b.bottom;
  await doOpen(post({ id: "P2", title: "SESTRIERE", hook: "GITA A", star_text: "MAESTRI GRATIS!", star_color: "#E30613", price_color: "#E30613",
    prices: [[null, "54 €"]], stops: [["06:30", "Opessina"], ["06:45", "Montegrosso"], ["07:00", "Asti"]], contacts: ["C1", "C2", "C3"] }));
  await wait(500);
  const covered = ALL().filter((cv) => cv.querySelector(".cartellino") && lines(cv).some((r) => hits(r, cv.querySelector(".cartellino").getBoundingClientRect())));
  test("siSposta", el("sbordaTutti").hidden && !covered.length && ALL().filter((cv) => cv.querySelector(".cartellino")).length === 3,
    `${el("sbordaTutti").textContent} | coperti ${covered.length}`);
  // Resta a destra, non sopra la tessera né sulle stelle, e non più piccolo del 70%.
  const bad = ALL().filter((cv) => { const t = cv.querySelector(".cartellino"); if (!t) return false; const b = t.getBoundingClientRect(), c = cv.getBoundingClientRect();
    return b.left < c.left + c.width / 2 || [...cv.querySelectorAll(".tessera, .stella, .scorri")].some((x) => hits(b, x.getBoundingClientRect()))
      || Number(getComputedStyle(t).getPropertyValue("--scala") || 1) < .7; });
  test("postoGiusto", !bad.length, `${bad.length} formati`);
  await save();
  await wait(250);

  // Nessun posto libero (meta lunga e partenze che riempiono le righe): il cartellino copre e la pagina lo dice.
  await doOpen(post({ id: "P5", title: "Valtournenche Cervinia\nBreuil Plateau Rosà", course: true, hook: "Gita sulla neve con il maestro gratis per tutti",
    stops: [["5:30", "Asti piazza Campo del Palio"], ["5:45", "Asti Est casello autostradale"], ["6:00", "Villanova d'Asti"], ["6:20", "Poirino rotonda"], ["6:40", "Carmagnola stazione"]],
    deadline: "2026-12-10", contacts: ["C1", "C2", "C3"] }));
  await wait(500);
  test("copre", !el("sbordaTutti").hidden && /cartellino della quota/i.test(el("sbordaTutti").textContent), el("sbordaTutti").textContent || "nessun avviso");

  // Impostazioni: i colori di stella e quota si salvano con i giorni e con gli eventi.
  // Un colore su cui la scritta non si legge: l'avviso dice quale.
  el("gq6").value = "#8a8a8a";
  el("gq6").dispatchEvent(new Event("input", { bubbles: true }));
  test("avvisoLeggibile", !el("avvisoGiorni").hidden && /quota di sabato/.test(el("avvisoGiorni").textContent), el("avvisoGiorni").textContent);
  el("gq6").value = "#ffffff";
  el("gq6").dispatchEvent(new Event("input", { bubbles: true }));
  el("coloreEventiStella").value = "#c2410c";
  el("coloreEventiStella").dispatchEvent(new Event("input", { bubbles: true }));
  const beforeD = WRITES.length;
  await saveDays();
  await wait(250);
  const saturday = (WRITES.slice(beforeD).find(([tb, op]) => tb === "trip_days" && op === "upsert") || [, , []])[2].find((x) => x.weekday === 6);
  const settings = (WRITES.slice(beforeD).find(([tb, op]) => tb === "social_settings" && op === "upsert") || [, , []])[2];
  const value = (k) => [].concat(settings).find((x) => x.key === k)?.value;
  test("salvaGiorni", !!saturday && saturday.color === "#084C8D" && saturday.star_color === "#084C8D" && saturday.price_color === "#FFFFFF",
    JSON.stringify(saturday));
  test("salvaEventi", value("event_color") === "#5B2A86" && value("event_star_color") === "#C2410C" && value("event_price_color") === "#FFFFFF",
    JSON.stringify(settings));
  await doOpen(post({ id: "P3", event_date: "2026-12-12", price_tag: true }));
  await wait(350);
  test("usatiNelPost", tagColor() === "#FFFFFF", tagColor());

  await doOpen(post({ kind: "sponsor", sponsor_id: "S1", title: "Campagna", price_tag: true, price_color: "#FFFFFF" }));
  await wait(250);
  test("campagna", !visible("fQuotaTag") && daForm().price_tag === false && daForm().price_color === null, `${visible("fQuotaTag")} ${daForm().price_tag}`);
  document.title = "RISULTATO " + r.join(" ");
} catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 800));
