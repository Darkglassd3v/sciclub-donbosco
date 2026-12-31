// Elenco soci (elenco.html), dalla 3.39: tornando indietro da una scheda si ritrova l'elenco com'era.
// - Ricerca, sci club, partenza (dalla 3.46.0), pagina e punto della pagina stanno nella voce della cronologia (history.state), quindi non
//   nell'indirizzo: dal menu l'elenco riparte dall'inizio.
// - Uno sci club o una partenza che non ci sono più non lasciano il filtro vuoto.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  // Come la lascia il browser quando si preme Indietro: seconda pagina, filtro, più in basso.
  history.replaceState({ q: "cognome", club: "DON BOSCO", departure: "SABATO|ASTI", page: 1, y: 300 }, "");
  const SOCI = [];
  for (let n = 1; n <= 120; n++) SOCI.push({ id: `m${n}`, card_number: String(n), last_name: `${n === 70 ? "ROSSI" : "COGNOME"}`, first_name: `N${n}`, payer_id: null, saturday_departure: "ASTI" });
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  FAKE.risposta = (t) => (t === "season_members" ? SOCI : t === "affiliated_clubs" ? [{ name: "SCI CLUB MONCALVO" }] : []);
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const label = () => el("paginaSoci").textContent;
    try {
      test("ritrovata", el("cercaSoci").value === "cognome" && el("filtroClub").value === "DON BOSCO" && el("filtroPartenza")?.value === "SABATO|ASTI" && /^Pagina 2 di 3 · 119 soci/.test(label()),
        `«${el("cercaSoci").value}» ${el("filtroClub").value} ${label()}`);
      test("punto", Math.abs(scrollY - 300) < 5, `a ${scrollY}`);
      // Avanti e di nuovo Indietro, senza toccare niente: il punto deve restare.
      test("puntoTenuto", history.state?.y === 300, JSON.stringify(history.state));
      el("pagSuccessiva").click();
      test("paginaRicordata", history.state?.page === 2 && history.state.q === "cognome" && history.state.departure === "SABATO|ASTI", JSON.stringify(history.state));
      el("cercaSoci").value = "rossi";
      el("cercaSoci").dispatchEvent(new Event("input"));
      test("ricercaRicordata", history.state?.q === "rossi" && history.state.page === 0 && !/rossi/i.test(location.href), JSON.stringify(history.state));
      // Aprendo la scheda si segna il punto della pagina (qui senza andarci).
      el("cercaSoci").value = "";
      el("cercaSoci").dispatchEvent(new Event("input"));
      scrollTo(0, 420);
      const link = document.querySelector("#elencoSoci a[href]");
      document.addEventListener("click", (e) => e.preventDefault(), { once: true });
      link.click();
      test("puntoRicordato", Math.abs((history.state?.y ?? -1) - scrollY) < 2 && scrollY > 0, `${JSON.stringify(history.state)} a ${scrollY}`);
      el("filtroClub").value = "";
      el("filtroPartenza").value = "";
      restoreList({ q: "", club: "CLUB TOLTO", departure: "SABATO|TOLTA", page: 0 });
      test("clubTolto", el("filtroClub").value === "", `filtro «${el("filtroClub").value}»`);
      test("partenzaTolta", el("filtroPartenza").value === "", `filtro «${el("filtroPartenza").value}»`);
      // Una ricerca scritta mentre l'elenco si carica vale più di quella ritrovata.
      const loading = loadMembers({ q: "cognome", club: "", page: 1 });
      el("cercaSoci").value = "rossi";
      el("cercaSoci").dispatchEvent(new Event("input"));
      await loading;
      test("ricercaNuova", el("cercaSoci").value === "rossi" && /^Pagina 1 di 1 · 1 socio/.test(label()), `«${el("cercaSoci").value}» ${label()}`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 900));
}
