// Social (social.html): la stella con una scritta (richiesta del 3/12/2026).
// - Gite, eventi e weekend hanno il campo «Scritta della stella» (24 caratteri al massimo): la scritta va in una
//   stella come quella del corso, appesa alla tessera, nel colore del giorno della gita.
// - Vuoto = nessuna stella; la scritta si salva senza spazi attorno (star_text) e si rilegge.
// - La scritta va a capo su due righe al massimo; una lunga rimpicciolisce e sta dentro la stella (la pagina non
//   segnala testi che sbordano); «Maestro gratis» resta grande (almeno 36 px su 1080).
// - Il colore della stella è quello della data (spunta «Stesso colore della data», di partenza) o uno scelto con
//   il selettore del colore, che si accende togliendo la spunta e parte dal colore della data (star_color).
// - Le campagne sponsor non hanno il campo.
const WRITES = [];
const REQ = [];
const post = (extra) => ({ kind: "gita", event_date: "2026-12-13", title: "Sestriere", subtitle: null, hook: null,
  stops: [["6:30", "Asti"]], prices: [], show_price: true, facts: [], contacts: [], course: false, published_at: null, caption: null,
  card_stop: null, deadline: null, sponsor_id: null, ...extra });
FAKE.risposta = (t, r) => {
  REQ.push([t, r.colonne]);
  const writing = r.filtri.find((f) => ["insert", "update", "upsert", "delete"].includes(f[0]));
  if (writing) { WRITES.push([t, writing[0], writing[1]]); return { id: "P1", ...post({}) }; }
  if (t === "sponsors") return [{ id: "S1", name: "Prova", level: "Sponsor", color_dark: "#14202E", color_light: "#FFFFFF", color_accent: "#FCCF02" }];
  if (t === "social_events") return r.colonne === "photo" ? [{ photo: null }] : [];
  return [];
};
window.addEventListener("load", () => setTimeout(async () => { try {
  const r = [];
  const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const visible = (id) => !!el(id) && !el(id).closest("[hidden]");
  const star = () => el("anteprime").querySelector(".cv .stella.scritta");
  const type = (value) => { el("fStella").value = value; el("fStella").dispatchEvent(new Event("input", { bubbles: true })); };

  const list = REQ.find(([t, c]) => t === "social_events" && c && c.startsWith("id,"));
  test("colonne", !!list && /(^|,)star_text(,|$)/.test(list[1]), list ? list[1].slice(-60) : "lista non letta");

  await doOpen(post({ id: "P1", star_text: "Maestro gratis" }));
  await wait(800);
  test("campo", visible("fStella") && el("fStella").value === "Maestro gratis" && el("fStella").maxLength === 24,
    `${visible("fStella")} «${el("fStella")?.value}» ${el("fStella")?.maxLength}`);
  test("etichetta", /Scritta della stella/.test(document.querySelector('label[for="fStella"]')?.textContent || ""),
    document.querySelector('label[for="fStella"]')?.textContent);
  // Il campo sta accanto al corso, in alto come la stella nel post.
  const fields = [...el("campiPost").children].filter((c) => c.dataset.campo && !c.closest("[hidden]") && !c.hidden).map((c) => c.dataset.campo);
  test("ordine", fields.indexOf("stella") === fields.indexOf("corso") + 1, fields.join(","));
  test("anteprima", /Maestro gratis/.test(star()?.textContent || ""), star()?.outerHTML.slice(0, 120));
  const words = () => star()?.querySelector("[data-stella]");
  const lines = () => Math.round(words().offsetHeight / parseFloat(getComputedStyle(words()).lineHeight));
  test("grande", parseFloat(words()?.style.fontSize) >= 36 && lines() <= 2, `${words()?.style.fontSize} ${lines()} righe`);

  type("Prova gratis coi maestri");
  await wait(800);
  test("lungoStaDentro", el("sbordaTutti").hidden && /Prova gratis coi maestri/.test(star()?.textContent || "") && lines() <= 2,
    `${el("sbordaTutti").textContent} ${lines()} righe`);

  type("   ");
  await wait(400);
  test("vuoto", !star() && daForm().star_text === null, `${daForm().star_text} ${!!star()}`);

  // Il colore: di partenza quello della data, il selettore spento.
  const fill = () => star()?.querySelector("polygon")?.getAttribute("fill");
  type("Maestro gratis");
  await wait(300);
  // Il colore della data è quello della tessera.
  const dayFill = fill(), cardColor = getComputedStyle(el("anteprime").querySelector(".cv .tessera")).backgroundColor;
  const hex = (rgb) => "#" + rgb.match(/\d+/g).slice(0, 3).map((n) => Number(n).toString(16).padStart(2, "0")).join("").toUpperCase();
  test("coloreData", el("fStellaData").checked && el("fStellaColore").disabled && daForm().star_color === null && !!dayFill && dayFill === hex(cardColor),
    `${el("fStellaData")?.checked} ${el("fStellaColore")?.disabled} ${daForm().star_color} ${dayFill} ${cardColor}`);
  el("fStellaData").click();
  await wait(300);
  test("selettoreAcceso", !el("fStellaColore").disabled && el("fStellaColore").value.toUpperCase() === dayFill,
    `${el("fStellaColore").disabled} ${el("fStellaColore").value}`);
  el("fStellaColore").value = "#b3261e";
  el("fStellaColore").dispatchEvent(new Event("input", { bubbles: true }));
  await wait(400);
  test("coloreScelto", fill() === "#B3261E" && daForm().star_color === "#B3261E", `${fill()} ${daForm().star_color}`);

  type("  Maestro gratis ");
  await wait(200);
  const before = WRITES.length;
  await save();
  await wait(400);
  const row = WRITES.slice(before).find(([t, op]) => t === "social_events" && (op === "update" || op === "insert"));
  test("salva", !!row && row[2].star_text === "Maestro gratis" && row[2].star_color === "#B3261E",
    row ? JSON.stringify([row[2].star_text, row[2].star_color]) : "niente salvato");
  test("colonneColore", /(^|,)star_color(,|$)/.test(list[1]), list[1].slice(-60));

  // Un post salvato con il colore scelto si riapre con la spunta tolta e il colore nel selettore.
  await doOpen(post({ id: "P4", star_text: "Maestro gratis", star_color: "#147A45" }));
  await wait(600);
  test("riapre", !el("fStellaData").checked && !el("fStellaColore").disabled && el("fStellaColore").value.toUpperCase() === "#147A45" && fill() === "#147A45",
    `${el("fStellaData").checked} ${el("fStellaColore").value} ${fill()}`);
  // Rimessa la spunta, il colore torna quello della data.
  el("fStellaData").click();
  await wait(400);
  test("tornaData", el("fStellaColore").disabled && daForm().star_color === null && fill() === dayFill, `${daForm().star_color} ${fill()}`);
  // Salvato, così il post dopo si apre senza la domanda sulle modifiche non salvate.
  await save();
  await wait(400);

  for (const kind of ["cena", "weekend"]) {
    await doOpen(post({ id: "P2", kind, title: "Prova", stops: [], end_date: kind === "weekend" ? "2026-12-14" : null, star_text: "Posti limitati" }));
    await wait(600);
    test(kind, visible("fStella") && /Posti limitati/.test(star()?.textContent || ""), `${visible("fStella")} ${star()?.textContent}`);
  }

  // Un evento senza data non ha la tessera: la stella sta al suo posto, in alto a destra, non sospesa a metà.
  await doOpen(post({ id: "P3", kind: "cena", title: "Prova", stops: [], event_date: null, star_text: "Posti limitati" }));
  await wait(600);
  const page = el("anteprime").querySelector(".cv"), box = page.getBoundingClientRect(), b = star()?.getBoundingClientRect();
  test("senzaTessera", !!b && !page.querySelector(".tessera") && box.right - b.right < box.width * .12 && b.top - box.top < box.height * .2,
    b ? `destra ${Math.round((box.right - b.right) / box.width * 100)}% alto ${Math.round((b.top - box.top) / box.height * 100)}%` : "niente stella");

  await doOpen(post({ kind: "sponsor", sponsor_id: "S1", title: "Campagna", star_text: "Sconto" }));
  await wait(300);
  test("campagna", !visible("fStella") && daForm().star_text === null && daForm().star_color === null,
    `${visible("fStella")} ${daForm().star_text} ${daForm().star_color}`);
  document.title = "RISULTATO " + r.join(" ");
} catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 800));
