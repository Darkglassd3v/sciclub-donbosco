// Soci (index.html), campo «Note» nella scheda del socio (richiesta del 3/12/2026: un buono regalo per gli skipass
// da scalare a ogni uscita, e altri accordi particolari che i volontari devono vedere):
// - sotto telefono ed email c'è il campo di testo «Note» (500 caratteri al massimo), salvato in members.notes;
// - la nota si salva com'è scritta (niente maiuscole forzate), senza spazi attorno; vuota è null;
// - aprendo una scheda la nota ricompare, e cambiarla conta come modifica da salvare;
// - il riepilogo prima del salvataggio la mostra;
// - nei risultati della ricerca la nota si vede sotto il nome, come testo (mai come HTML), così chi cerca il socio
//   dal pullman la legge senza aprire la scheda;
// - «Nuovo socio» la svuota.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const PRICE_LIST = [{ category: "TESSERA", name: "TESSERA ORDINARIA - REALE MUTUA NEVE", price: 40, min_role: "utente" }];
  const NOTE = "Buono regalo skipass 200 €: scalare sul foglietto <b>a ogni uscita</b>";
  const written = [];
  const searched = [];
  const M1 = { id: "M1", last_name: "ROSSI", first_name: "ANNA", phone: "333", birth_date: "1980-01-01",
    card_type: PRICE_LIST[0].name, card_number: "12", total: 40, paid: 0, updated_at: "1", notes: NOTE };
  FAKE.risposta = (t, r) => {
    if (t === "prices") return PRICE_LIST;
    if (t === "members" && r.filtri.some((f) => f[0] === "insert" || f[0] === "update")) {
      written.push(r.filtri.find((f) => f[0] === "insert" || f[0] === "update")[1]);
      return { id: "NUOVO", updated_at: "2" };
    }
    if (t === "members" && r.filtri.some((f) => f[0] === "eq" && f[1] === "id" && f[2] === "M1")) return [M1];
    // La ricerca per cognome (or(...ilike...) con le colonne dei risultati, indirizzo compreso); il controllo dei
    // doppioni chiede altre colonne e non trova nessuno.
    if (t === "members" && r.filtri.some((f) => f[0] === "or") && /(^|,)address(,|$)/.test(r.colonne || "")) {
      searched.push(r.colonne);
      return [M1];
    }
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const yes = async () => { await wait(300); document.querySelector("#finestraDomanda [data-si]")?.click(); await wait(600); };
  const summaryText = () => document.querySelector("#finestraDomanda")?.textContent.replace(/\s+/g, " ") || "";

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      await wait(400);
      const field = el("f_note");
      test("campo", field?.tagName === "TEXTAREA" && field.maxLength === 500 && field.labels?.[0]?.textContent.trim() === "Note"
        && field.closest("section") === el("f_email").closest("section"),
        field ? `${field.tagName} ${field.maxLength} «${field.labels?.[0]?.textContent.trim()}»` : "manca #f_note");

      el("f_cognome").value = "BIANCHI"; el("f_nome").value = "LUCA"; el("f_telefono").value = "333";
      el("f_data_nascita").value = "1990-02-02";
      [...el("f_tipologia_tessera").querySelectorAll("input")][0].click();
      field.value = "  Paga la sorella, avvisarla prima  ";
      const saving = save();
      await wait(300);
      test("riepilogo", summaryText().includes("Note") && summaryText().includes("Paga la sorella, avvisarla prima"),
        summaryText().slice(0, 200));
      await yes();
      await saving;
      test("salvata", written.at(-1)?.notes === "Paga la sorella, avvisarla prima", JSON.stringify(written.at(-1)?.notes));

      resetForm();
      test("vuotaDopo", el("f_note").value === "", `«${el("f_note").value}»`);

      await loadMember("M1");
      await wait(300);
      test("aperta", el("f_note").value === NOTE, `«${el("f_note").value}»`);
      test("nonModificata", !modified(), "la scheda appena aperta risulta già modificata");
      el("f_note").value = "   ";
      el("f_note").dispatchEvent(new Event("input", { bubbles: true }));
      test("modificata", modified(), "cambiare la nota non conta come modifica");
      const emptied = save();
      await yes();
      await emptied;
      test("vuotaNull", written.at(-1) && written.at(-1).notes === null, JSON.stringify(written.at(-1)?.notes));

      resetForm();
      el("searchInput").value = "ROSSI";
      await searchMembers();
      await wait(200);
      const row = el("searchResults").querySelector(".result-item");
      const shown = row?.querySelector(".nota-socio");
      test("ricerca", /(^|,)notes(,|$)/.test(searched.at(-1) || "") && !!shown && shown.textContent.includes("Buono regalo skipass 200 €")
        && shown.textContent.includes("<b>a ogni uscita</b>") && !row.querySelector("b"),
        `${searched.at(-1)} | ${row?.innerHTML.replace(/\s+/g, " ").slice(0, 200)}`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
