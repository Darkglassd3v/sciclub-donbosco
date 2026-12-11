// PAGINA: elenco.html
// RUOLO: admin
// Elenco soci sui dati veri, soci delle stagioni passate (11/12/2026): cercando un cognome che hanno solo soci non
// iscritti quest'anno, la tabella dice «Nessun iscritto … con questa ricerca.» e sotto compaiono i soci passati,
// tanti quanti ne trova il database (al massimo 5, con «Ce ne sono altri» oltre), con «Apri la scheda» se il ruolo
// ha Registra soci. Il risultato riporta solo numeri: il cognome cercato è un dato personale e non si stampa.
{
  const errors = [];
  window.addEventListener("error", (e) => errors.push(e.message));
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    test("cognomeScelto", Boolean(EXPECTED.cerca) && EXPECTED.quanti > 0, "nessun cognome solo fra i soci passati");
    const box = el("cercaSoci");
    box.value = EXPECTED.cerca.toLowerCase();
    box.dispatchEvent(new Event("input", { bubbles: true }));
    await wait(3000);
    const empty = document.querySelector("#elencoSoci td.vuota")?.textContent || "";
    test("nessunIscritto", /^Nessun iscritto \d{4}\/\d{2} con questa ricerca\.$/.test(empty.trim()), "la tabella non lo dice");
    const archive = el("archivioSoci");
    const rows = archive.querySelectorAll("li").length;
    test("mostrati", !archive.hidden && rows === Math.min(EXPECTED.quanti, 5), `${rows} contro ${Math.min(EXPECTED.quanti, 5)}`);
    test("altri", /Ce ne sono altri/.test(archive.textContent) === EXPECTED.quanti > 5, `quanti ${EXPECTED.quanti}`);
    const links = [...archive.querySelectorAll("a[href^='index.html?socio=']")].length;
    test("apriScheda", links === (canOpenCard ? rows : 0), `${links} pulsanti, soci=${canOpenCard}`);
    test("senzaErrori", !errors.length, errors.join(" / ").slice(0, 160));
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 150)})`; } }, 4000));
}
