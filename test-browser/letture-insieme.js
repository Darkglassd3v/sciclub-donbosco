// Pagine più pronte (dalla 3.43): le letture che non dipendono l'una dall'altra partono insieme. Ogni richiesta in fila
// costa un giro di rete, e sull'hotspot delle iscrizioni erano sette di seguito prima di poter cercare un socio.
// - All'apertura: al massimo tante letture in fila quante servono davvero, e i permessi (my_access) chiesti una volta.
// - Registra soci, scheda di un familiare a carico: scheda, familiari e abbonamenti insieme, poi il nucleo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const PAGES = [["memberForm", "soci", 2], ["elencoSoci", "elenco", 3], ["elencoMovimenti", "bilancio", 3], ["clubFogli", "stampe", 3]];
  let calls = [];
  FAKE.ritardo = (t) => { const from = performance.now(); calls.push({ t, from, to: from + 50 }); return 50; };
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  FAKE.rpc.print_clubs = "donbosco";
  FAKE.risposta = (t, r) => {
    const id = (field) => r.filtri.find((f) => f[0] === "eq" && f[1] === field)?.[2];
    if (t === "print_sheets") return ["corsisti", "abbonamenti"].map((sheet) => ({ sheet, fields: ["cognome", "nome"], sort_by: "cognome", group_by: [] }));
    if (t === "season_balance") return [{ season: "2026-09-01T00:00:00+00:00" }];
    if (t === "prices") return [{ category: "FAMIGLIA", name: "3 PERSONE", price: 50, min_role: "utente", insurance: null, people: 3 }];
    if (t === "members" && id("id") === "F") return [{ id: "F", last_name: "ROSSI", first_name: "FIGLIO", card_number: "7", updated_at: "1",
      enrolled_at: "2026-10-01", paid: 0, total: 0, payer_id: "C", payer: { last_name: "ROSSI", first_name: "CAPO" } }];
    if (t === "members" && id("id") === "C") return [{ id: "C", last_name: "ROSSI", first_name: "CAPO", family_discount: "3 PERSONE" }];
    if (t === "pass_status") return [{ pass_id: "p", pass_type: "10 VIAGGI", trips_used: 0, trips_total: 10, trips_left: 10, price: 100, day: "SABATO", member_id: "F" }];
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  // Quante letture, una dopo l'altra, prima dell'ultima risposta.
  const row = () => { for (const c of calls) c.row = 1 + Math.max(0, ...calls.filter((x) => x.to <= c.from + 1 && x !== c).map((x) => x.row || 1)); return Math.max(...calls.map((c) => c.row)); };
  const list = () => calls.map((c) => `${c.row}:${c.t}`).join(",");

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      const [, name, most] = PAGES.find(([id]) => document.getElementById(id));
      const depth = row();
      test(`${name}InFila`, depth <= most, `${depth} in fila: ${list()}`);
      test("permessiUnaVolta", calls.filter((c) => c.t === "rpc:my_access").length === 1, list());
      if (name === "soci") {
        calls = [];
        await loadMember("F");
        const cardDepth = row();
        test("schedaInFila", cardDepth <= 2, `${cardDepth} in fila: ${list()}`);
        test("schedaGiusta", el("f_payerDisplay").value === "ROSSI CAPO" && el("f_payer_id").value === "C" && householdHead?.agevolazione === "3 PERSONE"
          && savedPasses.length === 1 && openedMember?.id === "F" && el("f_numero_tessera").value === "7",
          `${el("f_payerDisplay").value} ${savedPasses.length} ${JSON.stringify(householdHead)}`);
      }
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 160)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 1500));
}
