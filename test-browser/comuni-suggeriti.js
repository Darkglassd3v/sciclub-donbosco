// Soci (index.html): Città di nascita e Città di residenza suggeriscono, mentre si scrive, l'elenco
// ufficiale della libreria (searchPlaces, 6/11), il nome uguale per primo; scelto il comune, la
// provincia si compila dall'elenco (dal 19/11/2026 sempre, anche sopra una scritta: provincia-dalla-citta.js).
// - Nascita: comuni e stati esteri esistiti alla data di nascita (nel 1957 c'è LU, non Lu e Cuccaro
//   Monferrato, nato nel 2019).
// - Residenza: solo i comuni di oggi (LU E CUCCARO MONFERRATO, non LU). Il CAP, che l'elenco non ha,
//   viene dalle schede (vista member_places), il più usato col comune.
// - L'elenco è della pagina, non un <datalist> (29/12/2026: scrivendo ASTI per intero, Chrome toglieva ASTI dai
//   suggerimenti e bisognava cancellare una lettera): il nome uguale resta, primo, e si può scegliere.
// - Scelta una voce, l'elenco si chiude e resta chiuso; toccando di nuovo il campo già scritto si riapre. Uscendo dal
//   campo si chiude, anche se la ricerca finisce dopo.
// - Da tastiera: frecce e Invio scelgono, Esc chiude; Invio sulla voce non salva la scheda.
// - Due comuni con lo stesso nome (SAMONE in AO e in TN): la provincia è quella della voce scelta.
// - Città cambiata (es. da NIZZA MONFERRATO ad ALESSANDRIA): provincia e CAP seguono il comune nuovo
//   (CAP dalle schede, o vuoto). Stessa città scelta di nuovo: il CAP scritto resta.
FAKE.risposta = (t) => t === "member_places" ? [
  { kind: "citta", place: "NIZZA MONFERRATO", province: "AT", postal_code: "14049", n: 202 },
  { kind: "citta", place: "ASTI", province: "AT", postal_code: "14100", n: 300 },
  { kind: "citta", place: "ASTI", province: "AT", postal_code: "14101", n: 2 },
  { kind: "nascita", place: "CANELLI", province: "AT", postal_code: null, n: 20 },
  { kind: "nascita", place: "ASTI", province: "AT", postal_code: null, n: 500 },
] : [];
window.addEventListener("load", () => setTimeout(async () => { try {
  const r = [];
  const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
  await new Promise((ok) => setTimeout(ok, 600));
  const list = (input) => document.getElementById(input.getAttribute("aria-controls") || "");
  const rows = (input) => (list(input) && !list(input).hidden ? [...list(input).querySelectorAll("[role=option]")] : []);
  const options = (input) => rows(input).map((o) => o.dataset.nome).join(",");
  const type = async (id, value) => { el(id).value = value; el(id).dispatchEvent(new Event("input", { bubbles: true })); await new Promise((ok) => setTimeout(ok, 300)); };
  await type("f_citta", "nizza m");
  test("residenza", options(el("f_citta")).split(",")[0] === "NIZZA MONFERRATO", options(el("f_citta")) || "nessun suggerimento");
  const birth = el("f_luogo_nascita"), wait = () => new Promise((ok) => setTimeout(ok, 300));
  birth.focus();
  for (const part of ["as", "ast", "asti"]) await type("f_luogo_nascita", part);
  test("nomeIntero", options(birth).split(",")[0] === "ASTI" && birth.getAttribute("aria-expanded") === "true", options(birth) || "elenco chiuso");
  rows(birth)[0]?.click();
  await wait();
  test("scelta", birth.value === "ASTI" && el("f_provincia_nascita").value === "AT" && !rows(birth).length && birth.getAttribute("aria-expanded") === "false",
    `${birth.value} ${el("f_provincia_nascita").value}, ${rows(birth).length} voci aperte`);
  birth.click();
  await wait();
  test("riapre", options(birth).split(",")[0] === "ASTI", options(birth) || "elenco chiuso");
  const key = (name) => { const e = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true }); birth.dispatchEvent(e); return e.defaultPrevented; };
  key("Escape");
  test("esc", !rows(birth).length && birth.value === "ASTI", `${rows(birth).length} voci aperte, ${birth.value}`);
  await type("f_luogo_nascita", "canel");
  key("ArrowDown");
  const active = document.getElementById(birth.getAttribute("aria-activedescendant") || "");
  test("frecce", active?.dataset.nome === "CANELLI" && active.getAttribute("aria-selected") === "true", active?.outerHTML?.slice(0, 80) || "nessuna voce attiva");
  const stopped = key("Enter");
  await wait();
  test("invio", stopped && birth.value === "CANELLI" && !rows(birth).length, `${stopped} ${birth.value}`);
  test("invioLibero", !key("Enter"), "Invio con l'elenco chiuso resta bloccato");
  birth.value = "asti";
  birth.dispatchEvent(new Event("input", { bubbles: true }));
  birth.dispatchEvent(new Event("blur"));
  await wait();
  test("uscita", !rows(birth).length, "uscendo dal campo l'elenco si apre lo stesso");
  el("f_provincia_nascita").value = "";
  await type("f_luogo_nascita", "samone");
  rows(birth).filter((o) => o.dataset.nome === "SAMONE").find((o) => /TN/.test(o.textContent))?.click();
  await wait();
  test("omonimo", el("f_provincia_nascita").value === "TN", `«${el("f_provincia_nascita").value}»`);
  await type("f_citta", "lu");
  const today = options(el("f_citta")).split(",");
  test("residenzaOggi", today[0] === "LU E CUCCARO MONFERRATO" && !today.includes("LU"), today.slice(0, 5).join(",") || "nessun suggerimento");
  await type("f_luogo_nascita", "canel");
  test("nascita", options(el("f_luogo_nascita")).split(",")[0] === "CANELLI", options(el("f_luogo_nascita")) || "nessun suggerimento");
  el("f_data_nascita").value = "1957-01-20";
  await type("f_luogo_nascita", "lu");
  const lu = options(el("f_luogo_nascita")).split(",");
  test("nascitaAllaData", lu[0] === "LU" && !lu.includes("LU E CUCCARO MONFERRATO"), lu.slice(0, 5).join(",") || "nessun suggerimento");
  // Come chi usa la pagina: entra nel campo, scrive o sceglie, esce.
  // Uscendo dal campo il browser manda «change» e subito dopo «blur»: tutti e due, come davvero.
  const choose = (id, value) => { el(id).dispatchEvent(new Event("focus")); el(id).value = value; el(id).dispatchEvent(new Event("change", { bubbles: true })); el(id).dispatchEvent(new Event("blur")); };
  el("f_provincia").value = ""; el("f_cap").value = "";
  choose("f_citta", "NIZZA MONFERRATO");
  await new Promise((ok) => setTimeout(ok, 300));
  test("provinciaCap", el("f_provincia").value === "AT" && el("f_cap").value === "14049", `${el("f_provincia").value} ${el("f_cap").value}`);
  el("f_cap").value = "14050";
  choose("f_citta", "NIZZA MONFERRATO");
  await new Promise((ok) => setTimeout(ok, 300));
  test("capGiàScritto", el("f_cap").value === "14050" && el("f_provincia").value === "AT", `${el("f_provincia").value} ${el("f_cap").value}`);
  choose("f_citta", "ALESSANDRIA");
  await new Promise((ok) => setTimeout(ok, 300));
  test("cambioCitta", el("f_provincia").value === "AL" && el("f_cap").value === "", `${el("f_provincia").value} «${el("f_cap").value}»`);
  el("f_provincia").value = ""; el("f_cap").value = "";
  choose("f_citta", "canelli");
  await new Promise((ok) => setTimeout(ok, 300));
  test("provinciaDallElenco", el("f_provincia").value === "AT" && el("f_cap").value === "", `${el("f_provincia").value} «${el("f_cap").value}»`);
  el("f_provincia_nascita").value = "";
  choose("f_luogo_nascita", "canelli");
  await new Promise((ok) => setTimeout(ok, 300));
  test("provinciaNascita", el("f_provincia_nascita").value === "AT", el("f_provincia_nascita").value);
  document.title = "RISULTATO " + r.join(" ");
} catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 400));
