// Fogli dei soci (stampe.html), dalla 3.39: colonne, ordine e gruppi vengono dalla tabella print_sheets.
// - La tabella «Contenuto dei fogli» dice colonne, ordine e gruppi in uso per corsisti e abbonamenti.
// - Il file dei corsisti segue la configurazione: colonna Corso, niente data di nascita, un titolo per corso.
// - La configurazione si rilegge a ogni scarico; se non si legge, nessun file e un messaggio.
// - Le note si chiedono al database solo se sono fra le colonne.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const SHEETS = [], FILES = [], COLUMNS = [];
  const letters = (c) => String.fromCharCode(65 + c);
  window.XLSX = { utils: {
    aoa_to_sheet: (rows) => {
      const sheet = { rows };
      rows.forEach((row, r) => row.forEach((v, c) => { sheet[letters(c) + (r + 1)] = { v, t: typeof v === "number" ? "n" : "s" }; }));
      return sheet;
    },
    decode_cell: (a) => ({ c: a.charCodeAt(0) - 65, r: Number(a.slice(1)) - 1 }),
    encode_cell: ({ r, c }) => letters(c) + (r + 1),
    book_new: () => ({ SheetNames: [], Sheets: {} }),
    book_append_sheet: (book, sheet, name) => { book.SheetNames.push(name); book.Sheets[name] = sheet; SHEETS.push([name, sheet]); },
  } };
  const config = [
    { sheet: "corsisti", fields: ["tessera", "cognome", "nome", "corso", "telefono"], sort_by: "cognome", group_by: ["corso"] },
    { sheet: "abbonamenti", fields: ["cognome", "nome", "gite"], sort_by: "tessera", group_by: [] }];
  let broken = false;
  const member = (id, last_name, course_type) => ({ id, last_name, first_name: "PROVA", card_number: id.slice(1), birth_place: "ASTI",
    birth_date: "2012-03-04", phone: "333", saturday_departure: null, sunday_departure: null, course_type, course_day: "SABATO", notes: last_name === "BIANCHI" ? "ALLERGIA ".repeat(20) : "NOTA" });
  FAKE.rpc.print_clubs = "donbosco";
  FAKE.errore = (t) => (broken && t === "print_sheets" ? { message: "rete assente" } : null);
  FAKE.risposta = (t, r) => {
    if (t === "print_sheets") return config;
    if (t === "members") { COLUMNS.push(r.colonne); return [member("m1", "BIANCHI", "CORSO SCI BABY FINO 10"), member("m2", "CARLI", "CORSO SCI ADULTI"), member("m3", "ALBERTI", "CORSO SCI ADULTI")]; }
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const download = async () => { SHEETS.length = FILES.length = 0; document.querySelector('.giorni-stampa [data-giorno="SABATO"]').click(); await wait(600); };

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      window.downloadPrintableExcel = (book, file) => FILES.push(file);
      const rows = () => [...document.querySelectorAll("#contenutoFogli tr")].map((tr) => [...tr.children].map(text).join("|"));
      test("tabella", rows()[0] === "Corsisti|N. tessera, Cognome, Nome, Corso, Telefono|Cognome e nome|Corso"
        && rows()[1] === "Abbonamenti e jolly|Cognome, Nome, Gite fatte|Numero di tessera|Nessuno", rows().join(" / "));
      test("dentroLoSchermo", document.documentElement.scrollWidth <= innerWidth, `largo ${document.documentElement.scrollWidth}`);
      await download();
      const sheet = SHEETS[0]?.[1];
      test("file", JSON.stringify(sheet?.rows.slice(1).map((row) => row.slice(0, 2).join(":"))) === JSON.stringify(
        ["N. tessera:Cognome", "CORSO SCI ADULTI: 2", "3:ALBERTI", "2:CARLI", "CORSO SCI BABY FINO 10: 1", "1:BIANCHI"]),
        JSON.stringify(sheet?.rows));
      // Il titolo del corso sta su tutta la riga, evidenziato, e non allarga la colonna delle tessere.
      test("titoloCorso", sheet?.A3?.s?.font?.bold && !sheet.A4.s.font.bold && sheet["!merges"].some((m) => m.s.r === 2 && m.e.r === 2 && m.e.c === 4)
        && sheet["!cols"][0].wch < 25, JSON.stringify([sheet?.A3?.s?.font, sheet?.["!merges"], sheet?.["!cols"]?.[0]]));
      test("senzaNote", COLUMNS.every((c) => !/notes/.test(c)), COLUMNS.join(" / "));
      config[0] = { ...config[0], fields: ["cognome", "nome", "note"], group_by: [] };
      await download();
      test("riletta", SHEETS[0]?.[1].rows[2].join("|") === "ALBERTI|PROVA|NOTA" && /notes/.test(COLUMNS.at(-1)) && /Note/.test(rows()[0]),
        `${SHEETS[0]?.[1].rows[2]} / ${rows()[0]}`);
      // Una nota lunga va a capo in una riga più alta, le altre righe restano come sono.
      const book = SHEETS[0]?.[1], tall = book?.["!rows"].map((row) => row.hpt) || [];
      test("notaLunga", book?.C4?.s?.alignment?.wrapText && tall[3] > 60 && tall[2] === 22, `${book?.C4?.s?.alignment?.wrapText} ${tall}`);
      // Due livelli: la tabella li dice in ordine e nel file il primo è più marcato e meno rientrato del secondo.
      config[0] = { ...config[0], group_by: ["partenza", "corso"] };
      await download();
      const levels = SHEETS[0]?.[1];
      test("dueLivelli", /Partenza, poi Corso/.test(rows()[0]) && levels?.rows[2][0] === "Senza partenza: 3" && levels.rows[3][0] === "CORSO SCI ADULTI: 2"
        && levels.A3.s.fill.fgColor.rgb !== levels.A4.s.fill.fgColor.rgb && !levels.A3.s.alignment.indent && levels.A4.s.alignment.indent === 1,
        `${rows()[0]} ${JSON.stringify(levels?.rows.slice(2, 4))}`);
      broken = true;
      await download();
      test("illeggibile", !FILES.length && !SHEETS.length && /non disponibile/i.test(text(el("contenutoFogli"))), `${FILES} «${text(el("contenutoFogli"))}»`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 800));
}
