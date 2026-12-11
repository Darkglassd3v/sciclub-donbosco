// Pagamenti (admin.html), dalla 3.34.0 (richiesta dell'11/12/2026): come ha pagato il nucleo.
// - «Incassa» apre la domanda con la scelta «Pagato con» (Contanti, Bonifico, Satispay), nessuna già scelta.
// - «Conferma incasso» senza scelta non incassa: la domanda resta aperta e dice di scegliere.
// - Con Satispay scelto, settle_household riceve method «satispay» insieme alla cifra confermata.
// - Nella tabella, sotto «Già versato», come ha pagato in italiano corrente («con Satispay», «in contanti»); niente
//   per i pagamenti di prima.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  const settled = [];
  const member = (id, surname, name, payer, total, paid, method) => ({ id, last_name: surname, first_name: name, payer_id: payer,
    card_number: "3", total, paid, balance: total - paid, payment_method: method });
  FAKE.risposta = (t, r) => {
    if (t === "rpc:settle_household") { settled.push(r.parametri); return [{ members_settled: 2, amount: 120 }]; }
    if (t === "households") return [{ head_id: "M", last_name: "ROSSI", first_name: "MARIO", enrolled_at: "2026-10-01",
      household_balance: 120, household_total: 300, household_paid: 180, dependents_count: 1 }];
    if (t === "members" && r.filtri.some((f) => f[0] === "in" && f[1] === "payer_id")) return [member("L", "ROSSI", "LUCA", "M", 100, 80, null), member("A", "ROSSI", "ANNA", "M", 50, 50, "contanti")];
    if (t === "members") return [member("M", "ROSSI", "MARIO", null, 200, 100, "satispay")];
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const question = () => document.querySelector("#finestraDomanda[open]");

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    await wait(500);
    const paidCell = (id) => text(document.querySelector(`tr[data-socio="${id}"] td[data-etichetta="Già versato"]`));
    test("tabella", /con Satispay/.test(paidCell("M")) && /in contanti/.test(paidCell("A")) && !/con |in /.test(paidCell("L")),
      `M «${paidCell("M")}», A «${paidCell("A")}», L «${paidCell("L")}»`);

    document.querySelector('button[data-chiedi="M"]')?.click();
    await wait(400);
    const radios = [...(question()?.querySelectorAll('input[type="radio"]') || [])];
    test("scelta", radios.map((x) => `${x.value}:${text(x.closest("label"))}`).join("|") === "contanti:Contanti|bonifico:Bonifico|satispay:Satispay"
      && radios.every((x) => !x.checked) && /Pagato con/.test(text(question())), radios.map((x) => x.value).join("|") || "nessuna scelta");

    question()?.querySelector("[data-si]")?.click();
    await wait(300);
    test("senzaScelta", Boolean(question()) && settled.length === 0 && /Scegliere come ha pagato/.test(text(question())),
      question() ? `incassi ${settled.length}` : "la domanda si è chiusa");
    const missing = question()?.querySelector("[data-manca]");
    test("annunciato", missing?.getAttribute("role") === "alert" && !missing.hidden, `role «${missing?.getAttribute("role")}»`);

    radios.find((x) => x.value === "satispay")?.click();
    question()?.querySelector("[data-si]")?.click();
    await wait(500);
    const call = settled[0] || {};
    test("incasso", !question() && call.head_id === "M" && call.expected === 120 && call.method === "satispay", JSON.stringify(call));
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 500));
}
