// Registra soci (index.html), prefisso internazionale accanto al telefono (richiesta del 29/12/2026: un socio con numero
// olandese): serve ai pulsanti Chiama e WhatsApp, al sollecito e al bot.
// - Socio nuovo: +39 già scritto; svuotato, si salva +39.
// - Scheda aperta: il prefisso salvato; cambiarlo è una modifica, e si salva quello scritto.
// - «Nuovo socio» dopo un numero estero: di nuovo +39.
// - Un prefisso che non è un numero ferma il salvataggio.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const CARD = { category: "TESSERA", name: "TESSERA ORDINARIA - REALE MUTUA NEVE", price: 40, min_role: "utente" };
  const M1 = { id: "M1", last_name: "ROSSI", first_name: "ANNA", phone: "612345678", phone_prefix: "+31", phone_full: "+31612345678",
    birth_date: "1980-01-01", card_type: CARD.name, card_number: "7", total: 40, paid: 0, updated_at: "1" };
  const written = [];
  FAKE.risposta = (t, r) => {
    if (t === "prices") return [CARD];
    if (t !== "members") return [];
    const write = r.filtri.find((f) => f[0] === "insert" || f[0] === "update");
    if (write) { written.push(write[1]); return [{ id: "NUOVO", updated_at: "2" }]; }
    return r.filtri.some((f) => f[0] === "eq" && f[1] === "id" && f[2] === "M1") ? [M1] : [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const saveNow = async () => {
    const saving = save();
    for (let i = 0; i < 20 && !el("finestraDomanda")?.open; i++) await wait(100);
    document.querySelector("#finestraDomanda [data-si]")?.click();
    await wait(600);
    await saving;
  };
  const fill = (cognome) => {
    el("f_cognome").value = cognome; el("f_nome").value = "PROVA"; el("f_telefono").value = "3331234567";
    [...el("f_tipologia_tessera").querySelectorAll("input")][0].click();
  };
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      await wait(400);
      const prefix = el("f_prefisso");
      test("nuovo", prefix?.value === "+39", prefix ? `«${prefix.value}»` : "campo assente");
      test("nome", /prefisso/i.test(prefix?.getAttribute("aria-label") || ""), "campo senza nome");
      await loadMember("M1");
      await wait(300);
      test("aperta", prefix.value === "+31" && el("f_telefono").value === "612345678" && !modified(), `${prefix.value} ${el("f_telefono").value}, modificata ${modified()}`);
      prefix.value = "+32";
      test("modificata", modified(), "cambiare il prefisso non conta come modifica");
      await saveNow();
      test("salvato", written.at(-1)?.phone_prefix === "+32" && written.at(-1)?.phone === "612345678", JSON.stringify(written.at(-1) || {}).slice(0, 80));
      resetForm();
      test("diNuovo39", prefix.value === "+39", `«${prefix.value}»`);
      await wait(300);
      fill("VUOTO");
      prefix.value = "";
      await saveNow();
      test("vuotoVale39", written.at(-1)?.last_name === "VUOTO" && written.at(-1)?.phone_prefix === "+39", `${written.at(-1)?.last_name} ${written.at(-1)?.phone_prefix}`);
      resetForm();
      await wait(300);
      fill("SBAGLIATO");
      prefix.value = "+NL";
      await saveNow();
      test("sbagliatoFerma", written.at(-1)?.last_name === "VUOTO", "salvato con un prefisso che non è un numero");
      document.title = "RISULTATO " + r.join(" ");
    } catch (e) { document.title = `RISULTATO ${r.join(" ")} eccezione=NO(${String(e?.message || e).slice(0, 120)})`; }
  }, 400));
}
