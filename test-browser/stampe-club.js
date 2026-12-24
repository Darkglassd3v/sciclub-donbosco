// Fogli dei soci (stampe.html), dalla 3.18: quali sci club entrano nei fogli.
// - «Sci club nei fogli» (con la sua etichetta): Don Bosco, Tutti e uno per sci club affiliato. La scelta arriva dal
//   database (print_clubs()); di partenza Don Bosco, perché lo Sci Club Moncalvo si organizza da solo.
// - Accanto alla scelta quanti soci restano fuori.
// - Cambiandola si salva nel database (set_print_clubs) e anteprima e file la seguono; se il salvataggio non
//   riesce, torna la scelta di prima e la pagina lo dice.
// - A 500 px niente esce dallo schermo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const SHEETS = [];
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
    book_append_sheet: (book, sheet, name) => { book.SheetNames.push(name); book.Sheets[name] = sheet; SHEETS.push([name, sheet.rows]); },
  } };
  const member = (id, last_name, club) => ({ id, last_name, first_name: "PROVA", card_number: id.slice(1), birth_place: "ASTI",
    birth_date: "2012-03-04", phone: "333", saturday_departure: "ASTI", sunday_departure: null, course_type: null, course_day: null,
    club_id: club });
  const saved = [];
  let failSave = false;
  FAKE.rpc.print_clubs = "donbosco";
  FAKE.rpc.set_print_clubs = null;
  FAKE.errore = (t, request) => {
    if (t !== "rpc:set_print_clubs") return null;
    if (failSave) return { message: "rete assente" };
    saved.push(request.parametri?.choice);
    return null;
  };
  FAKE.risposta = (t) => {
    if (t === "print_sheets") return [
      { sheet: "corsisti", fields: ["tessera", "cognome", "nome", "partenza", "corso", "luogo", "telefono"], sort_by: "cognome", by_course: false },
      { sheet: "abbonamenti", fields: ["tessera", "cognome", "nome", "partenza", "luogo", "nascita", "gite", "telefono"], sort_by: "cognome", by_course: false }];
    if (t === "members") return [member("m1", "BIANCHI", null), member("m2", "MORRA", 9), member("m3", "CARLI", null)];
    if (t === "pass_status") return [
      { member_id: "m1", day: "SABATO", trips_used: 1, trips_total: 5 },
      { member_id: "m2", day: "SABATO", trips_used: 0, trips_total: 5 },
      { member_id: "m3", day: "JOLLY", trips_used: 0, trips_total: 5 },
    ];
    if (t === "affiliated_clubs") return [{ id: 9, name: "SCI CLUB MONCALVO" }]   // come il database: numeri;
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const blocks = (day) => [...document.querySelectorAll(`[data-anteprima="${day}"] .blocco-anteprima`)]
    .map((b) => `${text(b.querySelector(".blocco-etichetta"))}=${text(b.querySelector(".blocco-numero"))}`).join(" | ");
  const choose = async (value) => {
    const select = el("clubFogli");
    if (!select) return;
    select.value = value;
    select.dispatchEvent(new Event("change", { bubbles: true }));
    await wait(300);
  };

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      window.downloadPrintableExcel = () => {};
      const select = el("clubFogli");
      const options = [...(select?.options || [])].map((o) => `${o.value}:${o.textContent.trim()}`).join("|");
      const label = document.querySelector('label[for="clubFogli"]');
      test("scelta", options === "donbosco:Don Bosco|tutti:Tutti|9:SCI CLUB MONCALVO" && /Sci club nei fogli/.test(text(label)),
        `opzioni «${options}», etichetta «${text(label)}»`);
      test("diPartenza", select?.value === "donbosco" && blocks("SABATO") === "Corsisti=0 | Abbonamenti 5 gite=1 | Jolly=1",
        `scelta ${select?.value}, anteprima ${blocks("SABATO")}`);
      test("esclusi", /1 socio/.test(text(el("notaClub"))), `nota «${text(el("notaClub"))}»`);
      test("notaAnnunciata", el("notaClub")?.getAttribute("aria-live") === "polite"
        && (el("clubFogli")?.getAttribute("aria-describedby") || "").split(" ").includes("notaClub"),
        `aria-live ${el("notaClub")?.getAttribute("aria-live")}, aria-describedby ${el("clubFogli")?.getAttribute("aria-describedby")}`);
      // Il file di partenza è quello dell'anteprima: solo Don Bosco.
      document.querySelector('.giorni-stampa [data-giorno="SABATO"]').click();
      await wait(800);
      const firstFile = (SHEETS.find(([n]) => n === "Tutti")?.[1] || []).slice(2).map((row) => row[1]).join(",");
      test("fileDonBosco", firstFile === "BIANCHI", `nel file ${firstFile}`);
      SHEETS.length = 0;
      // Mentre la scelta si salva, scelta e pulsanti sono fermi: un file non può uscire con la scelta di prima.
      FAKE.ritardo = (t) => (t === "rpc:set_print_clubs" ? 400 : 20);
      el("clubFogli").value = "tutti";
      el("clubFogli").dispatchEvent(new Event("change", { bubbles: true }));
      await wait(50);
      const busy = el("clubFogli").disabled && [...document.querySelectorAll(".giorni-stampa [data-giorno]")].every((b) => b.disabled);
      await wait(600);
      const free = !el("clubFogli").disabled && [...document.querySelectorAll(".giorni-stampa [data-giorno]")].every((b) => !b.disabled);
      test("fermiDuranteIlSalvataggio", busy && free, `durante ${busy}, dopo ${free}`);
      FAKE.ritardo = () => 20;
      saved.length = 0;
      el("clubFogli").value = "donbosco";
      el("clubFogli").dispatchEvent(new Event("change", { bubbles: true }));
      await wait(300);
      saved.length = 0;

      await choose("tutti");
      test("tutti", saved.join() === "tutti" && blocks("SABATO") === "Corsisti=0 | Abbonamenti 5 gite=2 | Jolly=1"
        && !/socio/.test(text(el("notaClub"))), `salvate ${saved.join()}, anteprima ${blocks("SABATO")}, nota «${text(el("notaClub"))}»`);

      await choose("9");
      test("moncalvo", saved.join() === "tutti,9" && blocks("SABATO") === "Corsisti=0 | Abbonamenti 5 gite=1 | Jolly=0",
        `salvate ${saved.join()}, anteprima ${blocks("SABATO")}`);
      test("notaConNome", /SCI CLUB MONCALVO/.test(text(el("notaClub"))), `nota «${text(el("notaClub"))}»`);
      document.querySelector('.giorni-stampa [data-giorno="SABATO"]').click();
      await wait(800);
      const [, rows = []] = SHEETS.find(([n]) => n === "Tutti") || [];
      const people = rows.slice(2).map((row) => row[1]).join(",");
      test("fileMoncalvo", people === "MORRA", `nel file ${people}`);

      failSave = true;
      await choose("donbosco");
      const toast = text(document.getElementById("statusToast"));
      test("erroreTorna", el("clubFogli").value === "9" && /rete assente/.test(toast)
        && blocks("SABATO") === "Corsisti=0 | Abbonamenti 5 gite=1 | Jolly=0", `scelta ${el("clubFogli").value}, avviso «${toast}»`);
      failSave = false;

      if (innerWidth <= 600) {
        const outside = [...document.querySelectorAll(".container-main *")]
          .filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1).map((x) => x.id || x.tagName);
        test("telefono", !outside.length, `fuori ${outside.slice(0, 5).join(" ")}`);
      }
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 800));
}
