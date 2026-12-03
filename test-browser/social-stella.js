// Social (social.html): la stella con una scritta (richiesta del 3/12/2026).
// - Gite, eventi e weekend hanno il campo «Scritta della stella» (24 caratteri al massimo): la scritta va in una
//   stella come quella del corso, appesa alla tessera, nel colore del giorno della gita.
// - Vuoto = nessuna stella; la scritta si salva senza spazi attorno (star_text) e si rilegge.
// - La scritta va a capo su due righe al massimo; una lunga rimpicciolisce e sta dentro la stella (la pagina non
//   segnala testi che sbordano); «Maestro gratis» resta grande (almeno 36 px su 1080).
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

  type("  Maestro gratis ");
  await wait(200);
  const before = WRITES.length;
  await save();
  await wait(400);
  const row = WRITES.slice(before).find(([t, op]) => t === "social_events" && (op === "update" || op === "insert"));
  test("salva", !!row && row[2].star_text === "Maestro gratis", row ? JSON.stringify(row[2].star_text) : "niente salvato");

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
  test("campagna", !visible("fStella") && daForm().star_text === null, `${visible("fStella")} ${daForm().star_text}`);
  document.title = "RISULTATO " + r.join(" ");
} catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 800));
