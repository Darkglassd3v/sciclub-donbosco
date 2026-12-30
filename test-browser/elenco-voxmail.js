// Elenco soci (elenco.html): il file per la mailing list di VOXmail (richiesta del 4/12/2026, guida in docs/VOXMAIL.md).
// - Pulsante «File per VOXmail (mailing list)» accanto ai due Excel, quindi solo per chi ha il permesso riepilogo
//   (il file contiene le email). È viola e ha l'icona della busta, per non confonderlo con gli Excel blu.
// - Sempre tutti i soci della stagione, anche se in pagina c'è una ricerca o il filtro sci club.
// - Una riga per indirizzo email valido, scritto in minuscolo e senza spazi; niente righe senza email o con un
//   indirizzo sbagliato. Chi ha un indirizzo sbagliato è nominato nell'avviso, per correggerlo nella scheda.
// - Una famiglia con lo stesso indirizzo ha una riga sola, col nome del capofamiglia anche se un familiare viene
//   prima per numero di tessera, e con abbonamenti, corsi e presciistica di tutti, uniti con « + ».
// - Prima riga con le intestazioni, nessuna riga di titolo sopra (VOXmail legge i nomi delle colonne dalla prima
//   riga): Email, Nome, Cognome, Sesso, Stagione, Abbonamento, Corso, Presciistica, Sci club. Foglio «VOXmail», file
//   voxmail-soci-2026-27-AAAA-MM-GG.xlsx.
// - Dalla 3.28 la colonna Sesso (M o F, quello del capofamiglia nelle famiglie, vuota se non è scelto nella scheda),
//   per scrivere «Caro» o «Cara» nelle newsletter.
const SHEETS = [];
const letters = (c) => String.fromCharCode(65 + c);
window.XLSX = { utils: {
  aoa_to_sheet: (rows) => {
    const sheet = {};
    rows.forEach((row, r) => row.forEach((v, c) => { sheet[letters(c) + (r + 1)] = { v, t: typeof v === "number" ? "n" : "s" }; }));
    SHEETS.push([rows, sheet]);
    return sheet;
  },
  decode_cell: (a) => ({ c: a.charCodeAt(0) - 65, r: Number(a.slice(1)) - 1 }),
  encode_cell: ({ r, c }) => letters(c) + (r + 1),
  book_new: () => ({}), book_append_sheet: (book, sheet, name) => SHEET_NAMES.push(name) }, writeFile() {} };
const SHEET_NAMES = [];
FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
FAKE.risposta = (t, r) => {
  if (t === "season_members") return [
    { id: "a", last_name: "ROSSI", first_name: "ANNA", card_number: "10", card_type: "ORDINARIA", course_type: "CORSO SCI ADULTI",
      course_day: "SABATO", email: " Anna@Example.it ", club: { name: "SCI CLUB MONCALVO" }, sex: "F" },
    { id: "b", last_name: "BIANCHI", first_name: "LUCA", card_number: "2", card_type: "ORDINARIA", email: "non-valida" },
    { id: "c", last_name: "VERDI", first_name: "ELIA", card_number: "100", card_type: "ORDINARIA", course_type: "CORSO SCI BABY",
      course_day: null, email: "verdi@example.it", sex: "M" },
    { id: "d", last_name: "ZETA", first_name: "ZOE", card_number: "50", card_type: "ORDINARIA", email: null },
    // Familiare di VERDI con lo stesso indirizzo (scritto diverso) e un numero di tessera più basso del capofamiglia.
    { id: "e", last_name: "ALFA", first_name: "ALDO", card_number: "1", card_type: null, member_insurance: "BASE", payer_id: "c",
      course_type: "CORSO SNOWBOARD", course_day: "DOMENICA", preski_type: "CORSO PRESCIISTICA",
      preski_label: "CORSO PRESCIISTICA + REALE MUTUA NEVE", email: "VERDI@example.it", sex: "F" },
  ];
  if (t === "prices") return [{ name: "TESSERA ORDINARIA - REALE MUTUA NEVE", price: 20, insurance: "BASE", min_role: "utente" }];
  if (t === "affiliated_clubs") return [{ name: "SCI CLUB MONCALVO" }];
  if (t === "member_passes") return [{ member_id: "a", pass_type: "10 VIAGGI SABATO" }, { member_id: "a", pass_type: "5 VIAGGI DOMENICA" },
    { member_id: "c", pass_type: "STAGIONALE" }, { member_id: "e", pass_type: "STAGIONALE" }, { member_id: "e", pass_type: "5 VIAGGI MARTEDI" }];
  return [];
};
window.addEventListener("load", () => setTimeout(async () => { try {
  const r = [];
  const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
  const saved = [];
  window.saveBook = (...args) => saved.push(args);
  const button = el("btnVoxmail");
  test("pulsante", Boolean(button) && button.closest("#zonaScarica") && !el("zonaScarica").hidden
    && button.textContent.trim() === "File per VOXmail (mailing list)" && Boolean(button.querySelector("svg[aria-hidden='true']")),
    button ? `«${button.textContent.trim()}» busta=${Boolean(button.querySelector("svg"))}` : "pulsante mancante");
  const color = (b) => b && getComputedStyle(b).backgroundColor;
  test("coloreDiverso", Boolean(button) && color(button) !== color(el("btnScaricaTutti")) && color(button) !== color(el("btnScaricaFiltrato"))
    && color(button) !== "rgba(0, 0, 0, 0)", `${color(button)} contro ${color(el("btnScaricaTutti"))}`);
  // Una ricerca in pagina non cambia il file: sempre tutta la stagione.
  el("cercaSoci").value = "rossi";
  el("cercaSoci").dispatchEvent(new Event("input"));
  await new Promise((ok) => setTimeout(ok, 300));
  button?.click();
  await new Promise((ok) => setTimeout(ok, 300));
  const [rows = []] = SHEETS[SHEETS.length - 1] || [];
  const [head = [], ...data] = rows;
  test("intestazioni", head.join("|") === "Email|Nome|Cognome|Sesso|Stagione|Abbonamento|Corso|Presciistica|Sci club", head.join("|") || "nessun foglio");
  test("righe", data.length === 2, `${data.length} righe: ${data.map((d) => d[0]).join(", ")}`);
  const row = (email) => data.find((d) => d[0] === email) || [];
  test("rossi", row("anna@example.it").join("|") === "anna@example.it|ANNA|ROSSI|F|2026/27|10 VIAGGI SABATO + 5 VIAGGI DOMENICA|CORSO SCI ADULTI (SABATO)||SCI CLUB MONCALVO",
    row("anna@example.it").join("|") || "riga di anna@example.it mancante");
  test("famiglia", row("verdi@example.it").join("|") === "verdi@example.it|ELIA|VERDI|M|2026/27|STAGIONALE + 5 VIAGGI MARTEDI"
    + "|CORSO SCI BABY + CORSO SNOWBOARD (DOMENICA)|CORSO PRESCIISTICA + REALE MUTUA NEVE|", row("verdi@example.it").join("|") || "riga della famiglia VERDI mancante");
  test("senzaEmailFuori", !data.some((d) => /non-valida|BIANCHI|ZETA/.test(d.join("|"))), data.map((d) => d.join("|")).join(" ; "));
  test("foglio", SHEET_NAMES[SHEET_NAMES.length - 1] === "VOXmail", SHEET_NAMES.join(","));
  test("nomeFile", /^voxmail-soci-2026-27-\d{4}-\d{2}-\d{2}\.xlsx$/.test(saved[saved.length - 1]?.[1] || ""), saved[saved.length - 1]?.[1]);
  // Un'email scritta male non sparisce in silenzio: l'avviso dice chi resta fuori, per correggerlo nella scheda.
  const toast = el("statusToast");
  test("avvisoEmailSbagliate", Boolean(toast) && toast.classList.contains("is-warning") && toast.textContent
    === "Scaricati 2 indirizzi per VOXmail. Indirizzo email non valido, da correggere nella scheda: BIANCHI LUCA.",
    toast ? `${toast.className}: ${toast.textContent}` : "nessun avviso");
  document.title = "RISULTATO " + r.join(" ");
} catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 600));
