// Elenco soci (elenco.html), colonna «Sesso» (richiesta del 5/12/2026: il sesso scelto nella scheda del socio,
// members.sex, si sceglie fra le colonne come le altre):
// - la finestra «Colonne» ha la voce «Sesso», spenta di partenza;
// - accesa, l'intestazione è «Sesso» e la cella mostra M o F, vuota per chi non ce l'ha;
// - la lettura dei soci chiede anche sex.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  localStorage.removeItem("sciclub-elenco-colonne");
  const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, "0")}`;
  const SOCI = [
    { id: id(1), card_number: "1", last_name: "ROSSI", first_name: "ANNA", card_type: "ORDINARIA", payer_id: null, sex: "F" },
    { id: id(2), card_number: "2", last_name: "VERDI", first_name: "PIA", card_type: "ORDINARIA", payer_id: null, sex: null },
  ];
  const REQ = [];
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  FAKE.risposta = (t, r) => {
    REQ.push([t, r.colonne]);
    if (t === "season_members") return SOCI;
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const headers = () => [...document.querySelectorAll("#elencoSoci thead th")].map(text);
  const row = (n) => document.querySelector(`#elencoSoci tr[data-socio="${id(n)}"]`);

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    await wait(400);
    const asked = REQ.find(([t, c]) => t === "season_members" && c && c.includes("last_name"));
    test("colonneLette", !!asked && /(^|,)\s*sex\s*(,|$)/.test(asked[1]), asked ? asked[1].slice(0, 120) : "soci non letti");

    el("btnColonne").click();
    await wait(200);
    const box = el("sceltaColonne").querySelector('input[value="sesso"]');
    test("voce", !!box && !box.checked && /Sesso/.test(text(box.closest("li"))), box ? `${box.checked} ${text(box.closest("li"))}` : "manca la voce sesso");
    box?.click();
    el("applicaColonne").click();
    await wait(300);
    const i = headers().indexOf("Sesso");
    test("intestazione", i > 0, headers().join("|"));
    const cell = row(1)?.children[i];
    test("cella", text(cell) === "F" && cell.dataset.etichetta === "Sesso", cell ? cell.outerHTML : "riga mancante");
    test("vuota", text(row(2)?.children[i]) === "", text(row(2)?.children[i]));
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 500));
}
