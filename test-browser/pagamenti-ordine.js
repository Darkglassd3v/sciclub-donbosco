// Pagamenti (admin.html), dalla 3.17.4: l'ordine dei nuclei.
// - Di partenza per numero di tessera crescente, per vedere chi deve pagare da più tempo. Il numero di un nucleo è
//   il più basso fra capofamiglia e familiari a carico; chi non ha un numero va in fondo.
// - «Ordina per» (con la sua etichetta) cambia l'ordine: tessera decrescente, cognome, da pagare dal più alto. Senza
//   tessera resta sempre in fondo nei due ordini per tessera.
// - La scelta resta in questo browser (localStorage «sciclub-pagamenti-ordine») e si ritrova all'apertura: a 500 px
//   la prova parte con «cognome» già salvato.
// - L'ordine vale anche per i nuclei trovati con la ricerca.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const KEY = "sciclub-pagamenti-ordine";
  const phone = innerWidth <= 600;
  try { phone ? localStorage.setItem(KEY, "cognome") : localStorage.removeItem(KEY); } catch (e) {}

  const household = (id, surname, balance) => ({ head_id: id, last_name: surname, first_name: "CAPO", enrolled_at: "2026-10-01",
    household_balance: balance, household_total: balance, household_paid: 0, dependents_count: 0 });
  const member = (id, surname, payer, card) => ({ id, last_name: surname, first_name: payer ? "FIGLIO" : "CAPO", payer_id: payer,
    card_number: card, total: 0, paid: 0, balance: 0 });
  FAKE.risposta = (t, r) => {
    // Come il database: in ordine di cognome.
    if (t === "households") return [household("C", "AMATO", 100), household("B", "BIANCHI", 50),
      household("A", "ROSSI", 20), household("D", "VERDI", 80)];
    if (t === "members" && r.filtri.some((f) => f[0] === "in" && f[1] === "payer_id")) return [member("B1", "BIANCHI", "B", "2")];
    if (t === "members") return [member("A", "ROSSI", null, "30"), member("B", "BIANCHI", null, "5"),
      member("C", "AMATO", null, null), member("D", "VERDI", null, "12")];
    return [];
  };

  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const order = () => [...document.querySelectorAll("#displayArea .unit-title")].map((x) => x.textContent.trim().split(" ")[0]).join(",");
  const choose = async (value) => {
    const select = el("ordinaNuclei");
    if (!select) return;
    select.value = value;
    select.dispatchEvent(new Event("change", { bubbles: true }));
    await wait(100);
  };

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const select = el("ordinaNuclei");
    const label = select && document.querySelector(`label[for="ordinaNuclei"]`);
    test("menu", Boolean(select) && /Ordina per/.test(label?.textContent || ""), `menu ${Boolean(select)}, etichetta «${label?.textContent || ""}»`);

    if (phone) {
      test("sceltaRicordata", select?.value === "cognome" && order() === "AMATO,BIANCHI,ROSSI,VERDI", `scelta ${select?.value}, ordine ${order()}`);
    } else {
      test("tesseraDiPartenza", select?.value === "tessera" && order() === "BIANCHI,VERDI,ROSSI,AMATO", `scelta ${select?.value}, ordine ${order()}`);
    }

    await choose("tessera-desc");
    test("tesseraDecrescente", order() === "ROSSI,VERDI,BIANCHI,AMATO", `ordine ${order()}`);
    await choose("cognome");
    test("cognome", order() === "AMATO,BIANCHI,ROSSI,VERDI", `ordine ${order()}`);
    await choose("da-pagare");
    let saved = null;
    try { saved = localStorage.getItem(KEY); } catch (e) {}
    test("daPagare", order() === "AMATO,VERDI,BIANCHI,ROSSI" && saved === "da-pagare", `ordine ${order()}, salvato ${saved}`);

    await choose("tessera");
    el("cercaNucleo").value = "capo";
    el("cercaNucleo").dispatchEvent(new Event("input", { bubbles: true }));
    await wait(100);
    test("conLaRicerca", order() === "BIANCHI,VERDI,ROSSI,AMATO", `ordine ${order()}`);
    try { localStorage.removeItem(KEY); } catch (e) {}
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 800));
}
