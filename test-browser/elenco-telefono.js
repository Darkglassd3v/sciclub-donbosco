// Elenco soci (elenco.html), ricerca per numero di telefono (richiesta del 9/12/2026: «ho ricevuto una chiamata, penso
// da un socio, ma non so chi è»): il numero si scrive com'è e si vede il nucleo di chi ce l'ha.
// - «333 123 4567», «+39 347 987 6543», «0039 3479876543»: il socio con quel numero e tutto il suo nucleo; si cerca in
//   phone_full, il numero col prefisso del paese (dalla 3.42.0), e un numero estero si trova con e senza prefisso;
// - un pezzo di almeno 6 cifre basta; il numero del capofamiglia non tesserato quest'anno trova il suo nucleo (la
//   lettura dei capofamiglia fuori elenco chiede anche phone_full);
// - cinque cifre o meno restano il numero di tessera esatto («333» è la tessera 333, non un telefono);
// - la casella dice che si può cercare per telefono.
// Il client finto restituisce solo le colonne chieste, come il database: una colonna non chiesta non c'è.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  localStorage.removeItem("sciclub-elenco-colonne");
  const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, "0")}`;
  const SOCI = [
    { id: id(1), card_number: "3", last_name: "ROSSI", first_name: "MARIO", card_type: "ORDINARIA", payer_id: null, phone_full: "+393331234567" },
    { id: id(2), card_number: "40", last_name: "ROSSI", first_name: "LUCA", card_type: "ORDINARIA", payer_id: id(1), phone_full: null },
    { id: id(3), card_number: "7", last_name: "BIANCHI", first_name: "ANNA", card_type: "ORDINARIA", payer_id: null, phone_full: "+393479876543" },
    { id: id(4), card_number: "333", last_name: "VERDI", first_name: "PIA", card_type: "ORDINARIA", payer_id: null, phone_full: "+31687654321" },
    { id: id(6), card_number: "12", last_name: "VIOLA", first_name: "EVA", card_type: "ORDINARIA", payer_id: null, phone_full: "+393933310000" },
    { id: id(5), card_number: "9", last_name: "NERI", first_name: "GINO", card_type: "ORDINARIA", payer_id: id(9), phone_full: null },
  ];
  // Il capofamiglia di NERI GINO non è tesserato quest'anno: la pagina lo legge a parte, per id.
  const FUORI = [{ id: id(9), last_name: "NERI", first_name: "PAOLO", tax_code: null, name_key: "NERI PAOLO", phone_full: "+390141123456" }];
  const only = (rows, columns) => rows.map((row) => Object.fromEntries(Object.entries(row)
    .filter(([k]) => new RegExp(`(^|[\\s,])${k}\\s*(,|$)`).test(columns))));
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  FAKE.risposta = (t, r) => {
    if (t === "season_members") return only(SOCI, r.colonne);
    return t === "members" && r.filtri.some((f) => f[0] === "in" && f[1] === "id") ? only(FUORI, r.colonne) : [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const shown = () => [...document.querySelectorAll("#elencoSoci tr[data-socio]")].map((tr) => tr.dataset.socio).sort();
  const names = (ids) => ids.map((x) => SOCI.find((s) => s.id === x)?.first_name || x).join(",");
  const search = async (text) => {
    const box = el("cercaSoci");
    box.value = text;
    box.dispatchEvent(new Event("input", { bubbles: true }));
    await wait(200);
    return shown();
  };

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, got, want) => r.push(`${nome}=${JSON.stringify(got) === JSON.stringify(want) ? "ok"
      : `NO(trovati ${names(got) || "nessuno"}, attesi ${names(want)})`}`);
    await wait(400);
    test("conSpazi", await search("333 123 4567"), [id(1), id(2)]);
    test("conPiu39", await search("+39 347 987 6543"), [id(3)]);
    test("con0039", await search("0039 3479876543"), [id(3)]);
    test("pezzo", await search("1234567"), [id(1), id(2)]);
    // Il 39 degli italiani non è un pezzo del numero: «393331» non trova anche tutti i +39 333 1….
    test("pezzoCon393", await search("393331"), [id(6)]);
    test("esteroConPrefisso", await search("+31 6 87654321"), [id(4)]);
    test("esteroSenza", await search("687654321"), [id(4)]);
    test("capofamigliaFuori", await search("0141 123456"), [id(5)]);
    test("tessera", await search("333"), [id(4)]);
    const hint = `${el("cercaSoci").placeholder} ${document.querySelector('label[for="cercaSoci"]')?.textContent || ""}`;
    r.push(`suggerimento=${/telefono/i.test(hint) ? "ok" : `NO(${hint.slice(0, 120)})`}`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 500));
}
