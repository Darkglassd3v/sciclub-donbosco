// Pagamenti (admin.html), dalla 3.20: un nucleo si trova anche col numero di tessera di chiunque ne faccia parte.
// - Un termine di sole cifre è il numero di tessera esatto, senza contare gli zeri davanti: «2» trova il nucleo
//   BIANCHI (il familiare a carico ha la 2), non la 12 né la 20.
// - Insieme al nome vale per la stessa persona: «bianchi 5» trova il capofamiglia con la 5, «verdi 5» niente.
// - Etichetta e segnaposto dicono che si cerca anche per numero tessera.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  try { localStorage.removeItem("sciclub-pagamenti-ordine"); } catch (e) {}
  const household = (id, surname, balance) => ({ head_id: id, last_name: surname, first_name: "CAPO", enrolled_at: "2026-10-01",
    household_balance: balance, household_total: balance, household_paid: 0, dependents_count: 0 });
  const member = (id, surname, payer, card) => ({ id, last_name: surname, first_name: payer ? "FIGLIO" : "CAPO", payer_id: payer,
    card_number: card, total: 0, paid: 0, balance: 0 });
  FAKE.risposta = (t, r) => {
    if (t === "households") return [household("C", "AMATO", 100), household("B", "BIANCHI", 50),
      household("A", "ROSSI", 20), household("D", "VERDI", 80)];
    if (t === "members" && r.filtri.some((f) => f[0] === "in" && f[1] === "payer_id")) return [member("B1", "BIANCHI", "B", "2")];
    if (t === "members") return [member("A", "ROSSI", null, "20"), member("B", "BIANCHI", null, "5"),
      member("C", "AMATO", null, null), member("D", "VERDI", null, "12")];
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const shown = () => [...document.querySelectorAll("#displayArea .unit-title")].map((x) => x.textContent.trim().split(" ")[0]).join(",");
  const search = async (q) => {
    el("cercaNucleo").value = q;
    el("cercaNucleo").dispatchEvent(new Event("input", { bubbles: true }));
    await wait(100);
    return shown();
  };
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      let got = await search("2");
      test("familiare", got === "BIANCHI", `trovati «${got}»`);
      got = await search("12");
      test("capofamiglia", got === "VERDI", `trovati «${got}»`);
      got = await search("020");
      test("zeri", got === "ROSSI", `trovati «${got}»`);
      got = await search("bianchi 5");
      test("conNome", got === "BIANCHI", `trovati «${got}»`);
      got = await search("verdi 5");
      test("altraPersona", got === "", `trovati «${got}»`);
      got = await search("bianchi");
      test("nomeComePrima", got === "BIANCHI", `trovati «${got}»`);
      const label = document.querySelector('label[for="cercaNucleo"]')?.textContent || "";
      test("etichetta", /numero tessera/i.test(label + " " + el("cercaNucleo").placeholder), `«${label}» «${el("cercaNucleo").placeholder}»`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 800));
}
