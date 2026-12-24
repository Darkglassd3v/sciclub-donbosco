// Fogli dei soci (stampe.html), dalla 3.18: quando la scelta degli sci club non si può leggere.
// - A 1280 px print_clubs() non risponde: la scelta resta ferma con un messaggio e i pulsanti per scaricare sono
//   spenti, perché i fogli uscirebbero con una scelta che non è quella salvata.
// - A 500 px print_clubs() restituisce uno sci club che non c'è più: la pagina mostra Don Bosco e i fogli non sono vuoti.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const broken = innerWidth > 600;
  FAKE.rpc.print_clubs = "13";
  FAKE.errore = (t) => (broken && t === "rpc:print_clubs" ? { message: "rete assente" } : null);
  const member = (id, last_name, club) => ({ id, last_name, first_name: "PROVA", card_number: id.slice(1), birth_place: "ASTI",
    birth_date: "2012-03-04", phone: "333", saturday_departure: "ASTI", sunday_departure: null, course_type: null, course_day: null,
    club_id: club });
  FAKE.risposta = (t) => {
    if (t === "print_sheets") return [
      { sheet: "corsisti", fields: ["tessera", "cognome", "nome", "partenza", "corso", "luogo", "telefono"], sort_by: "cognome", by_course: false },
      { sheet: "abbonamenti", fields: ["tessera", "cognome", "nome", "partenza", "luogo", "nascita", "gite", "telefono"], sort_by: "cognome", by_course: false }];
    if (t === "members") return [member("m1", "BIANCHI", null), member("m2", "MORRA", 9)];
    if (t === "pass_status") return [{ member_id: "m1", day: "SABATO", trips_used: 1, trips_total: 5 },
      { member_id: "m2", day: "SABATO", trips_used: 0, trips_total: 5 }];
    if (t === "affiliated_clubs") return [{ id: 9, name: "SCI CLUB MONCALVO" }];
    return [];
  };
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const blocks = (day) => [...document.querySelectorAll(`[data-anteprima="${day}"] .blocco-anteprima`)]
    .map((b) => `${text(b.querySelector(".blocco-etichetta"))}=${text(b.querySelector(".blocco-numero"))}`).join(" | ");
  window.addEventListener("load", () => setTimeout(() => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      const buttons = [...document.querySelectorAll(".giorni-stampa [data-giorno]")];
      if (broken) {
        test("sceltaFerma", el("clubFogli")?.disabled && /non disponibile/i.test(text(el("notaClub"))), `nota «${text(el("notaClub"))}»`);
        test("pulsantiSpenti", buttons.length === 3 && buttons.every((b) => b.disabled), `pulsanti ${buttons.map((b) => b.disabled)}`);
      } else {
        test("sceltaVecchia", el("clubFogli")?.value === "donbosco" && blocks("SABATO") === "Corsisti=0 | Abbonamenti 5 gite=1 | Jolly=0"
          && buttons.every((b) => !b.disabled), `scelta «${el("clubFogli")?.value}», anteprima ${blocks("SABATO")}`);
      }
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 900));
}
