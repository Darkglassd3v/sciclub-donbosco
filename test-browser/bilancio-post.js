// Bilancio (bilancio.html), dalla 3.31.0: movimenti raggruppati per post collegato (richiesta del 10/12/2026), per una
// vista più compatta: le fatture delle inserzioni di una campagna erano una riga ciascuna (dieci per un solo post).
// - «Raggruppa per post collegato» parte attivo: i movimenti dello stesso post (almeno due fra quelli mostrati)
//   diventano una riga sola, al posto del più recente, con il titolo del post, quanti movimenti sono, le fatture
//   allegate («2 su 3»), la voce (o «Più voci») e l'importo netto. Un post con un solo movimento resta una riga normale.
// - «Mostra i 3 movimenti» (aria-expanded) apre le righe del gruppo, ognuna con le sue azioni (fattura, Elimina);
//   resta aperto quando l'elenco si ridisegna. Il «Totale movimenti» non cambia.
// - La voce scelta in «Mostra la voce» filtra prima di raggruppare.
// - Tolto il segno di spunta, l'elenco torna una riga per movimento.
// - Sul telefono (500 px) le righe chiuse non si vedono e niente esce dallo schermo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const SEASON = "2026-09-01T00:00:00+00:00";
  const POSTS = [
    { id: "P1", kind: "evento", title: "GITA VAL THORENS", event_date: "2026-12-06" },
    { id: "P2", kind: "evento", title: "PRESCIISTICA", event_date: "2026-10-16" },
    { id: "P3", kind: "evento", title: "SESTRIERE", event_date: "2026-10-04" },
    { id: "P4", kind: "evento", title: "CENA SOCIALE", event_date: "2026-09-20" },
  ];
  const entry = (id, entry_date, kind, category, amount, post) => ({ id, season: SEASON, entry_date, kind, category,
    description: `Movimento ${id}`, quantity: 1, unit_price: amount, amount, social_event_id: post, advanced_by_id: null,
    advanced_by: null, refunded_on: null, refund_id: null, created_at: `${entry_date}T10:00:00Z` });
  const ENTRIES = [
    entry("A1", "2026-12-05", "USCITA", "Pubblicità", 10, "P1"),
    entry("A2", "2026-12-03", "USCITA", "Pubblicità", 12.5, "P1"),
    entry("B1", "2026-11-30", "USCITA", "Altro", 20, null),
    entry("A3", "2026-11-28", "USCITA", "Pubblicità", 7.5, "P1"),
    entry("C1", "2026-10-20", "USCITA", "Pubblicità", 30, "P2"),
    entry("C2", "2026-10-14", "ENTRATA", "Contributo", 100, "P2"),
    entry("D1", "2026-10-01", "USCITA", "Pubblicità", 5, "P3"),
    // Si annullano: 0,30 − 0,10 − 0,20 fa −2,8e-17 coi decimali del computer, e la riga diceva «− € 0,00» (review).
    entry("Z1", "2026-09-20", "ENTRATA", "Contributo", 0.3, "P4"),
    entry("Z2", "2026-09-15", "USCITA", "Altro", 0.1, "P4"),
    entry("Z3", "2026-09-10", "USCITA", "Altro", 0.2, "P4"),
  ];
  FAKE.rpc.ledger_social_events = POSTS;
  FAKE.risposta = (t) => {
    if (t === "season_balance") return [{ season: SEASON, bank_current: 1000, members_collected: 0, other_income: 100,
      total_collected: 100, expenses: 85, bank_opening: 0, bank_opening_set: true }];
    if (t === "ledger_entries") return ENTRIES;
    if (t === "ledger_receipts") return ["A1", "A2", "C1"].map((entry_id) => ({ entry_id, file_name: `${entry_id}.pdf` }));
    return [];
  };
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const visible = () => [...document.querySelectorAll("#elencoMovimenti tr")].filter((tr) => tr.getClientRects().length);
  const rowOf = (id) => document.querySelector(`#elencoMovimenti td[data-id="${id}"]`)?.closest("tr");
  const shownIds = () => visible().map((tr) => tr.querySelector("td[data-id]")?.dataset.id || (/Totale/.test(text(tr)) ? "TOT" : "G"));
  const groupRow = (title) => visible().find((tr) => !tr.querySelector("td[data-id]") && text(tr).includes(title));
  const toggle = (title) => groupRow(title)?.querySelector("button[aria-expanded]");
  const choose = (id, value) => { el(id).value = value; el(id).dispatchEvent(new Event("change", { bubbles: true })); };

  window.addEventListener("load", () => setTimeout(() => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);

    const box = el("raggruppaPost");
    test("casella", box?.type === "checkbox" && box.checked && /post/i.test(text(box.closest("label"))), "manca o non è attiva");

    let ids = shownIds();
    test("compatto", ids.join(",") === "G,B1,G,D1,G,TOT", `righe ${ids.join(",")}`);
    const g1 = text(groupRow("GITA VAL THORENS"));
    test("gruppo", /3 movimenti/.test(g1) && /fatture allegate[^0-9]*2 su 3/i.test(g1) && /Pubblicità/.test(g1)
      && /−\s*€?\s*30,00/.test(g1), `riga «${g1}»`);
    const g2 = text(groupRow("PRESCIISTICA"));
    test("piuVoci", /Più voci/.test(g2) && /\+\s*€?\s*70,00/.test(g2), `riga «${g2}»`);
    const g4 = text(groupRow("CENA SOCIALE"));
    test("zero", /\+\s*€?\s*0,00/.test(g4) && !/−/.test(g4), `riga «${g4}»`);
    test("chiuso", ["A1", "A2", "A3"].every((id) => rowOf(id) && !rowOf(id).getClientRects().length)
      && toggle("GITA VAL THORENS")?.getAttribute("aria-expanded") === "false"
      && /Mostra i 3 movimenti/.test(text(toggle("GITA VAL THORENS"))), `pulsante «${text(toggle("GITA VAL THORENS"))}»`);
    const total = text(visible().at(-1));
    test("totale", /Totale movimenti[^0-9]*15,00/.test(total), `totale «${total}»`);

    toggle("GITA VAL THORENS")?.click();
    ids = shownIds();
    test("aperto", ids.join(",") === "G,A1,A2,A3,B1,G,D1,G,TOT" && toggle("GITA VAL THORENS")?.getAttribute("aria-expanded") === "true"
      && /Nascondi/.test(text(toggle("GITA VAL THORENS"))), `righe ${ids.join(",")}`);
    // La riga del gruppo dice già il post: le sue righe non lo ripetono.
    test("senzaRipetere", !/Collegato a/.test(text(rowOf("A1"))), `riga «${text(rowOf("A1"))}»`);
    test("azioniDentro", !!rowOf("A1")?.querySelector('[data-azione="fattura"]') && !!rowOf("A3")?.querySelector('[data-azione="allega"]')
      && !!rowOf("A2")?.querySelector('[data-azione="chiedi"]'), "mancano i pulsanti nelle righe del gruppo");

    choose("filtroVoce", "");
    test("restaAperto", shownIds().join(",") === "G,A1,A2,A3,B1,G,D1,G,TOT", `righe ${shownIds().join(",")}`);

    if (innerWidth <= 600) {
      const outside = [...document.querySelectorAll(".tabella-movimenti *")]
        .filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1).map((x) => text(x).slice(0, 30));
      test("telefono", !outside.length, `fuori dallo schermo: ${outside.join(" | ")}`);
      toggle("GITA VAL THORENS")?.click();
      test("telefonoChiuso", ["A1", "A2", "A3"].every((id) => rowOf(id) && !rowOf(id).getClientRects().length), "righe chiuse visibili");
      toggle("GITA VAL THORENS")?.click();
    }

    choose("filtroVoce", "Pubblicità");
    ids = shownIds();
    test("conVoce", ids.join(",") === "G,A1,A2,A3,C1,D1,TOT", `righe ${ids.join(",")}`);
    choose("filtroVoce", "");

    if (box) { box.checked = false; box.dispatchEvent(new Event("change", { bubbles: true })); }
    ids = shownIds();
    test("senzaGruppi", ids.join(",") === "A1,A2,B1,A3,C1,C2,D1,Z1,Z2,Z3,TOT" && /Collegato a/.test(text(rowOf("A1"))), `righe ${ids.join(",")}`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 900));
}
