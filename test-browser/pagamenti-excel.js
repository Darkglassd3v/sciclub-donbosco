// Pagamenti (admin.html), dalla 3.29: l'Excel della situazione dei pagamenti, da stampare (richiesta del 9/12/2026).
// - Pulsante «Scarica la situazione (Excel)» nella barra di ricerca e filtri, alto almeno 44 px. Lo vede chi apre la
//   pagina: ha già il permesso pagamenti.
// - Scarica i nuclei mostrati, nello stesso ordine della pagina: segue «Solo nuclei da incassare o a credito», la
//   ricerca e «Ordina per».
// - Una riga per socio, il capofamiglia e sotto i familiari a carico. Colonne: Nucleo familiare (cognome e nome del
//   capofamiglia), Ruolo (Capofamiglia o A carico, vuoto per chi paga solo per sé), Numero tessera, Cognome, Nome,
//   Quota, Già versato, Da pagare, Da incassare dal nucleo (solo sulla riga del capofamiglia, così la
//   somma della colonna non conta due volte lo stesso nucleo), Pagato con (dalla 3.34.0: Contanti, Bonifico o
//   Satispay, vuota per i pagamenti di prima).
// - Importi come numeri, sommabili in Excel, scritti in euro; un saldo sotto zero si legge «a credito € 30,00», e la
//   colonna è larga quanto il testo che Excel mostra (stretta, mostrerebbe «####»).
// - In cima una riga col titolo: stagione, filtro, ricerca, quando è stato scaricato, totale da incassare e totale a
//   credito, come i riquadri della pagina. Foglio «Pagamenti 2026-27», file pagamenti-stagione-2026-27-AAAA-MM-GG.xlsx
//   (con «-ricerca» se c'è una ricerca); restano ferme le due righe d'intestazione.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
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
    book_new: () => ({}), book_append_sheet: (book, sheet, name) => SHEET_NAMES.push(name) },
    // Il testo che Excel mostra per un numero formattato: qui volutamente lungo, per vedere che la colonna lo segue.
    SSF: { format: (numFmt, v) => (v < 0 ? `a credito € ${-v},00`.padEnd(30, ".") : `€ ${v},00`) },
    writeFile() {} };
  const SHEET_NAMES = [];
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";

  const household = (id, surname, name, balance, total) => ({ head_id: id, last_name: surname, first_name: name,
    enrolled_at: "2026-10-01", household_balance: balance, household_total: total, household_paid: total - balance, dependents_count: 0 });
  const member = (id, surname, name, payer, card, total, paid, method = null) => ({ id, last_name: surname, first_name: name,
    payer_id: payer, card_number: card, total, paid, balance: total - paid, payment_method: method });
  FAKE.risposta = (t, r) => {
    // Come il database: in ordine di cognome.
    if (t === "households") return [household("B", "BIANCHI", "ANNA", -30, 100), household("M", "ROSSI", "MARIO", 120, 300)];
    if (t === "members" && r.filtri.some((f) => f[0] === "in" && f[1] === "payer_id")) return [member("L", "ROSSI", "LUCA", "M", "40", 100, 80)];
    if (t === "members") return [member("M", "ROSSI", "MARIO", null, "3", 200, 100, "satispay"),
      member("B", "BIANCHI", "ANNA", null, "7", 100, 130, "bonifico")];
    return [];
  };

  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const saved = [];

  window.addEventListener("load", () => setTimeout(async () => { try {
    // Qui e non prima: shared.js, caricato dopo la prova, ridefinirebbe saveBook.
    window.saveBook = (...args) => saved.push(args);
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const button = [...document.querySelectorAll(".comandi button")].find((b) => b.textContent.trim() === "Scarica la situazione (Excel)");
    test("pulsante", Boolean(button) && button.getBoundingClientRect().height >= 44,
      button ? `alto ${button.getBoundingClientRect().height} px` : "manca");
    if (!button) throw new Error("pulsante mancante");

    button.click();
    await wait(300);
    const [rows = [], sheet = {}] = SHEETS[0] || [];
    const [[title = ""] = [], head = [], ...data] = rows;
    test("titolo", /^Situazione dei pagamenti della stagione 2026\/27 · solo nuclei da incassare o a credito · scaricata il \d{2}\/\d{2}\/\d{4} alle \d{2}:\d{2} · da incassare € 120,00 · a credito € 30,00$/.test(title), title);
    test("colonne", head.join("|") === "Nucleo familiare|Ruolo|Numero tessera|Cognome|Nome|Quota|Già versato|Da pagare|Da incassare dal nucleo|Pagato con",
      head.join("|"));
    const expected = [
      ["ROSSI MARIO", "Capofamiglia", "3", "ROSSI", "MARIO", 200, 100, 100, 120, "Satispay"],
      ["ROSSI MARIO", "A carico", "40", "ROSSI", "LUCA", 100, 80, 20, "", ""],
      ["BIANCHI ANNA", "", "7", "BIANCHI", "ANNA", 100, 130, -30, -30, "Bonifico"],
    ];
    test("righe", JSON.stringify(data) === JSON.stringify(expected), JSON.stringify(data));
    const format = (address) => sheet[address]?.s?.numFmt || "";
    test("euro", ["F3", "G3", "H5", "I5"].every((a) => /€/.test(format(a))) && /a credito/.test(format("H5")) && !format("C3"),
      `F3 ${format("F3")}, H5 ${format("H5")}, C3 ${format("C3")}`);
    // Larga quanto il testo formattato più lungo (30 caratteri × 1,3 + 3), non quanto il numero.
    const width = (c) => sheet["!cols"]?.[c]?.wch || 0;
    test("larghezza", width(7) >= 42 && width(8) >= 42, `H ${width(7)}, I ${width(8)}`);
    test("file", /^pagamenti-stagione-2026-27-\d{4}-\d{2}-\d{2}\.xlsx$/.test(saved[0]?.[1] || "") && SHEET_NAMES[0] === "Pagamenti 2026-27"
      && JSON.stringify(saved[0]?.[2]) === JSON.stringify({ righe: 2 }), `${saved[0]?.[1]}, foglio ${SHEET_NAMES[0]}, blocco ${JSON.stringify(saved[0]?.[2])}`);

    // Con la ricerca: solo i nuclei trovati, e il titolo lo dice.
    el("cercaNucleo").value = "anna";
    el("cercaNucleo").dispatchEvent(new Event("input", { bubbles: true }));
    await wait(100);
    button.click();
    await wait(300);
    const [rows2 = []] = SHEETS[1] || [];
    test("ricerca", rows2.length === 3 && rows2[2][4] === "ANNA" && / · ricerca «anna» · /.test(rows2[0][0])
      && / · da incassare € 0,00 · a credito € 30,00$/.test(rows2[0][0]) && /-ricerca-\d{4}-\d{2}-\d{2}\.xlsx$/.test(saved[1]?.[1] || ""),
      `${rows2.length} righe, «${rows2[0]?.[0]}», ${saved[1]?.[1]}`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 800));
}
