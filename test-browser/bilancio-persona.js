// Bilancio (bilancio.html), dalla 3.31.0: quanto ha ricevuto una persona (richiesta del 10/12/2026).
// Il rimborso non è un'entrata del club (sbaglierebbe il saldo) né un'uscita (la spesa anticipata lo è già): la pagina
// mostra per persona le spese anticipate, i rimborsi ricevuti e i totali della stagione, senza toccare le cifre in alto.
// - «Mostra la persona» elenca in ordine alfabetico solo chi ha spese anticipate o rimborsi nella stagione.
// - Scelta una persona: le sue spese anticipate e una riga «Rimborso ricevuto» per ogni rimborso della stagione
//   (non quelli delle stagioni prima), senza «Elimina»; al posto di «Totale movimenti» le spese anticipate,
//   quanto ha ricevuto dal club (rimborsi e spese segnate a mano come rimborsate) e quanto deve ancora avere, o il
//   credito, come nel riquadro in alto (ledger_refund_balance). Dalla 3.32.0 queste tre cifre stanno in cima
//   all'elenco, prima delle righe, e le righe non ripetono «a COGNOME NOME»: la persona è già scelta (10/12/2026).
// - Con una voce scelta: solo le sue spese di quella voce e il totale della voce, senza righe di rimborso.
// - Saldo, entrate e uscite in alto restano quelli del database; tornando a «Tutte le persone» torna tutto l'elenco.
// - Sul telefono (500 px) niente esce dallo schermo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const SEASON = "2026-09-01T00:00:00+00:00";
  const entry = (id, entry_date, kind, category, amount, extra = {}) => ({ id, season: SEASON, entry_date, kind, category,
    description: null, quantity: 1, unit_price: amount, amount, social_event_id: null, advanced_by_id: null, advanced_by: null,
    refunded_on: null, refund_id: null, created_at: `${entry_date}T10:00:00Z`, ...extra });
  const ENTRIES = [
    entry("E1", "2026-11-20", "USCITA", "Pubblicità", 40,
      { advanced_by_id: "PR", advanced_by: "ROSSI MARIO", refund_id: "R2", refunded_on: "2026-11-25" }),
    entry("E6", "2026-11-18", "USCITA", "Altro", 20, { advanced_by_id: "PC", advanced_by: "CONTI ELENA", refund_id: "R3", refunded_on: "2026-11-19" }),
    entry("E2", "2026-11-10", "USCITA", "Pullman", 60, { advanced_by_id: "PR", advanced_by: "ROSSI MARIO" }),
    entry("E5", "2026-10-02", "USCITA", "Maestri", 100),
    entry("E4", "2026-10-01", "ENTRATA", "Contributo", 500),
    // Segnata a mano come rimborsata («Segna come rimborsata»): refunded_on senza refund_id.
    entry("E3", "2026-09-30", "USCITA", "Altro", 25, { advanced_by_id: "PB", advanced_by: "BIANCHI ANNA", refunded_on: "2026-10-06" }),
  ];
  const REFUNDS = [
    { id: "R3", person_id: "PC", amount: 50, refund_date: "2026-11-19", method: "BONIFICO" },
    { id: "R2", person_id: "PR", amount: 50, refund_date: "2026-11-25", method: "CONTANTI" },
    // Stagione prima: non conta nei totali della stagione e non compare.
    { id: "R1", person_id: "PR", amount: 30, refund_date: "2026-08-15", method: "BONIFICO" },
    { id: "R0", person_id: "PV", amount: 10, refund_date: "2026-05-01", method: "CONTANTI" },
  ].sort((a, b) => b.refund_date.localeCompare(a.refund_date));
  const PEOPLE = [
    { id: "PR", last_name: "ROSSI", first_name: "MARIO" }, { id: "PB", last_name: "BIANCHI", first_name: "ANNA" },
    { id: "PC", last_name: "CONTI", first_name: "ELENA" }, { id: "PV", last_name: "VERDI", first_name: "LUCA" },
  ];
  const BALANCE = [
    { person_id: "PR", person: "ROSSI MARIO", owed: 60, credit: 10 },
    { person_id: "PB", person: "BIANCHI ANNA", owed: 0, credit: 0 },
    { person_id: "PC", person: "CONTI ELENA", owed: 0, credit: 30 },
    { person_id: "PV", person: "VERDI LUCA", owed: 0, credit: 0 },
  ];
  FAKE.rpc.ledger_social_events = [];
  FAKE.risposta = (t) => {
    if (t === "season_balance") return [{ season: SEASON, bank_current: 1234.5, members_collected: 0, other_income: 500,
      total_collected: 500, expenses: 245, bank_opening: 0, bank_opening_set: true }];
    if (t === "ledger_entries") return ENTRIES;
    if (t === "ledger_people") return PEOPLE;
    if (t === "ledger_refund_balance") return BALANCE;
    if (t === "ledger_refunds") return REFUNDS;
    return [];
  };
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const rows = () => [...document.querySelectorAll("#elencoMovimenti tr")].filter((tr) => tr.getClientRects().length);
  const rowTexts = () => rows().map(text);
  const choose = (id, value) => { el(id).value = value; el(id).dispatchEvent(new Event("change", { bubbles: true })); };
  const kpis = () => ["kSaldo", "kExtra", "kUscite", "kTotale"].map((k) => text(el(k))).join(" | ");

  window.addEventListener("load", () => setTimeout(() => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const before = kpis();

    const filter = el("filtroPersona");
    const options = filter ? [...filter.options].map((o) => o.textContent.trim()) : [];
    test("opzioni", options.join(",") === "Tutte le persone,BIANCHI ANNA,CONTI ELENA,ROSSI MARIO", `opzioni «${options.join(",")}»`);
    test("etichetta", /persona/i.test(text(document.querySelector('label[for="filtroPersona"]'))), "manca l'etichetta");
    if (!filter) { document.title = "RISULTATO " + r.join(" "); return; }

    let all = rowTexts();
    test("tuttiSenzaRimborsi", all.length === 7 && !all.some((x) => /Rimborso ricevuto/i.test(x)) && /Totale movimenti.*255,00/.test(all.at(-1)),
      `righe ${all.length}, ultima «${all.at(-1)}»`);

    // Senza persona scelta ogni spesa anticipata dice di chi è.
    test("nomeConTutti", all.some((x) => /Da rimborsare a ROSSI MARIO/.test(x)) && all.some((x) => /Rimborsata il 25\/11\/2026 a ROSSI MARIO/.test(x)),
      `righe «${all.join(" / ")}»`);

    choose("filtroPersona", "PR");
    let shown = rowTexts();
    const refundRow = shown.find((x) => /Rimborso ricevuto/i.test(x)) || "";
    const head = shown.slice(0, 3).join(" / ");
    test("riepilogoInAlto", /^Spese anticipate[^0-9]*100,00/i.test(shown[0] || "") && /^Ricevuto dal club[^0-9]*50,00/i.test(shown[1] || "")
      && /^Ancora da avere[^0-9]*50,00/i.test(shown[2] || "") && !shown.some((x) => /Totale movimenti/.test(x)), `in cima «${head}»`);
    test("righePersona", shown.length === 6 && /Rimborso ricevuto/i.test(shown[3]) && /Pubblicità/.test(shown[4]) && /Pullman/.test(shown[5])
      && shown.filter((x) => /Rimborso ricevuto/i.test(x)).length === 1, `righe «${shown.join(" / ")}»`);
    test("senzaNome", /Rimborsata il 25\/11\/2026/.test(shown[4]) && /Da rimborsare/.test(shown[5])
      && !shown.slice(3).some((x) => /ROSSI MARIO/.test(x)), `righe «${shown.slice(3).join(" / ")}»`);
    test("rigaRimborso", /contanti/i.test(refundRow) && /50,00/.test(refundRow) && /25\/11\/2026/.test(refundRow)
      && !rows().find((tr) => /Rimborso ricevuto/i.test(text(tr)))?.querySelector('button[data-azione="chiedi"]'), `riga «${refundRow}»`);

    choose("filtroPersona", "PB");
    shown = rowTexts();
    test("segnataAMano", /Spese anticipate[^0-9]*25,00/i.test(shown.join(" ")) && /Ricevuto dal club[^0-9]*25,00/i.test(shown.join(" "))
      && /In pari/i.test(shown.join(" ")), `righe «${shown.join(" / ")}»`);

    choose("filtroPersona", "PC");
    shown = rowTexts();
    test("credito", /Ricevuto dal club[^0-9]*50,00/i.test(shown.join(" ")) && /Credito[^0-9]*30,00/i.test(shown.join(" "))
      && /bonifico/i.test(shown.join(" ")), `righe «${shown.join(" / ")}»`);

    choose("filtroPersona", "PR");
    choose("filtroVoce", "Pullman");
    shown = rowTexts();
    test("conVoce", shown.length === 2 && /Pullman/.test(shown[0]) && /Totale Pullman[^0-9]*60,00/.test(shown[1]),
      `righe «${shown.join(" / ")}»`);
    // Persona e voce senza movimenti insieme: non «nessun movimento nella stagione», che sarebbe falso (review).
    choose("filtroVoce", "Maestri");
    shown = rowTexts();
    test("sceltaVuota", shown.length === 1 && /Nessun movimento per questa scelta/i.test(shown[0]), `righe «${shown.join(" / ")}»`);
    choose("filtroVoce", "");

    test("cifreInAlto", kpis() === before, `prima «${before}», dopo «${kpis()}»`);

    if (innerWidth <= 600) {
      choose("filtroPersona", "PR");
      const outside = [...document.querySelectorAll(".tabella-movimenti *, .filtro-voce *")]
        .filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1).map((x) => text(x).slice(0, 30));
      test("telefono", !outside.length, `fuori dallo schermo: ${outside.join(" | ")}`);
    }

    choose("filtroPersona", "");
    all = rowTexts();
    test("tornaTutto", all.length === 7 && /Totale movimenti/.test(all.at(-1)), `righe ${all.length}`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 900));
}
