// Bilancio (bilancio.html), dalla 3.17.2: il credito dei rimborsi si scala dalle spese anticipate.
// - Chi ha spese ancora da rimborsare e un credito che avanza da un rimborso precedente deve riavere solo la
//   differenza: spese 20,55 meno credito 2,13 fanno 18,42, scritto accanto al nome, con sotto il dettaglio.
// - Il totale «Spese anticipate da rimborsare» somma queste differenze: 18,42 + 10,00 = 28,42.
// - Chi ha solo credito non abbassa il totale degli altri (il totale non scende sotto quello che il club deve);
//   accanto al nome resta «credito 5,00».
// - Sul telefono (500 px) niente esce dallo schermo.
// I numeri del database (ledger_refund_balance) non cambiano: la differenza la fa la pagina.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const SEASON = "2026-09-01T00:00:00+00:00";
  const BALANCE = [
    { person_id: "PF", person: "COSSETTA FEDERICO", owed: 20.55, credit: 2.13 },
    { person_id: "PR", person: "ROSSI MARIO", owed: 10, credit: 0 },
    { person_id: "PV", person: "VERDI LUCA", owed: 0, credit: 5 },
  ];
  FAKE.rpc.ledger_social_events = [];
  FAKE.risposta = (t) => {
    if (t === "season_balance") return [{ season: SEASON, bank_current: 1000, members_collected: 0, other_income: 0,
      total_collected: 0, expenses: 30.55, bank_opening: 0, bank_opening_set: true }];
    if (t === "ledger_refund_balance") return BALANCE;
    if (t === "ledger_refunds") return [{ id: "R1", person_id: "PF", amount: 200, refund_date: "2026-11-27", method: "CONTANTI" }];
    if (t === "ledger_people") return [{ id: "PF", last_name: "COSSETTA", first_name: "FEDERICO" }];
    return [];
  };
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const person = (id) => document.querySelector(`#kDaRimborsarePersone button[data-rimborso="${id}"]`)?.closest("li");

  window.addEventListener("load", () => setTimeout(() => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);

    const total = text(el("kDaRimborsare"));
    test("totaleNetto", /28,42/.test(total), `totale «${total}»`);

    const pf = text(person("PF"));
    test("nettoPersona", /^COSSETTA FEDERICO\s*€?\s*18,42/.test(pf), `riga «${pf}»`);
    test("dettaglio", /spese[^0-9]*20,55/i.test(pf) && /credito[^0-9]*2,13/i.test(pf), `riga «${pf}»`);

    const pr = text(person("PR"));
    test("senzaCredito", /^ROSSI MARIO\s*€?\s*10,00/.test(pr) && !/credito/i.test(pr), `riga «${pr}»`);

    const pv = text(person("PV"));
    test("soloCredito", /VERDI LUCA/.test(pv) && /credito[^0-9]*5,00/i.test(pv) && !/−|-\s*€?\s*5/.test(pv.replace(/credito.*/i, "")),
      `riga «${pv}»`);

    if (innerWidth <= 600) {
      const outside = [...document.querySelectorAll("#kpiDaRimborsare *")]
        .filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1).map((x) => text(x).slice(0, 30));
      test("telefono", !outside.length, `fuori dallo schermo: ${outside.join(" | ")}`);
    }
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 900));
}
