// Soci (index.html), il sesso del socio salvato nella scheda (richiesta del 5/12/2026): i bottoni M/F, che prima
// servivano solo a proporre il codice fiscale, si salvano in members.sex e si scelgono a mano. Senza sesso il controllo
// del codice fiscale non propone niente: con il sesso salvato, aprendo la scheda il codice sbagliato si vede subito.
// - Aprendo una scheda il bottone del suo sesso è già scelto; senza sesso nessuno dei due, anche dopo un socio che
//   ce l'aveva.
// - Cambiare il sesso conta come modifica da salvare.
// - Il salvataggio manda sex «M» o «F», e null se non è scelto; «Nuovo socio» lo svuota.
// - Il riepilogo prima del salvataggio mostra il sesso dopo la data di nascita, «non scritto» in rosso se manca.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const PRICE_LIST = [{ category: "TESSERA", name: "TESSERA ORDINARIA - REALE MUTUA NEVE", price: 40, min_role: "utente" }];
  const written = [];
  const M1 = { id: "M1", last_name: "ROSSI", first_name: "ANNA", phone: "333", birth_date: "1980-01-01",
    card_type: PRICE_LIST[0].name, card_number: "12", total: 40, paid: 0, updated_at: "1", sex: "F" };
  const M2 = { ...M1, id: "M2", last_name: "VERDI", first_name: "PIA", card_number: "13", sex: null };
  FAKE.risposta = (t, r) => {
    if (t === "prices") return PRICE_LIST;
    if (t === "members" && r.filtri.some((f) => f[0] === "insert" || f[0] === "update")) {
      written.push(r.filtri.find((f) => f[0] === "insert" || f[0] === "update")[1]);
      return { id: "NUOVO", updated_at: "2" };
    }
    for (const m of [M1, M2]) if (t === "members" && r.filtri.some((f) => f[0] === "eq" && f[1] === "id" && f[2] === m.id)) return [m];
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  // La conferma del salvataggio arriva dopo le letture della scheda: si aspetta che sia aperta, poi «Salva».
  const yes = async () => {
    for (let i = 0; i < 30 && !el("finestraDomanda")?.open; i++) await wait(100);
    document.querySelector("#finestraDomanda [data-si]")?.click();
    await wait(600);
  };
  const summaryRow = () => [...document.querySelectorAll("#finestraDomanda tr")].map((tr) => tr.textContent.replace(/\s+/g, " ").trim())
    .find((t) => t.startsWith("Sesso")) || "manca la riga Sesso";
  const chosen = () => document.querySelector("input[name=sessoCF]:checked")?.value || "nessuno";

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      await wait(400);
      await loadMember("M1");
      await wait(300);
      test("aperta", chosen() === "F", chosen());
      test("nonModificata", !modified(), "la scheda appena aperta risulta già modificata");
      document.querySelector("input[name=sessoCF][value=M]").click();
      test("modificata", modified(), "cambiare il sesso non conta come modifica");
      const saving = save();
      for (let i = 0; i < 30 && !el("finestraDomanda")?.open; i++) await wait(100);
      test("riepilogo", summaryRow() === "Sesso M", summaryRow());
      await yes();
      await saving;
      test("salvato", written.at(-1)?.sex === "M", JSON.stringify(written.at(-1)?.sex));

      await loadMember("M2");
      await wait(300);
      test("senzaSesso", chosen() === "nessuno", chosen());

      resetForm();
      test("nuovoVuoto", chosen() === "nessuno", chosen());
      // Il numero di tessera proposto arriva dopo «Nuovo socio»: arrivato durante la conferma, la farebbe ripetere.
      await wait(400);
      el("f_cognome").value = "BIANCHI"; el("f_nome").value = "LUCA"; el("f_telefono").value = "333";
      el("f_data_nascita").value = "1990-02-02";
      [...el("f_tipologia_tessera").querySelectorAll("input")][0].click();
      const emptyOne = save();
      for (let i = 0; i < 30 && !el("finestraDomanda")?.open; i++) await wait(100);
      test("riepilogoVuoto", summaryRow() === "Sesso non scritto" && !![...document.querySelectorAll("#finestraDomanda tr")]
        .find((tr) => tr.textContent.trim().startsWith("Sesso"))?.querySelector("td.manca"),
        summaryRow());
      await yes();
      await emptyOne;
      test("nonSceltoNull", written.at(-1) && "sex" in written.at(-1) && written.at(-1).sex === null, `${written.length} salvataggi, ultimo ${JSON.stringify(written.at(-1)?.sex)}`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
