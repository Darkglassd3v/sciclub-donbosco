// Pagamenti (admin.html), «Incassa una parte» (dalla 3.48.0, richiesta del 2/1/2027: in una famiglia di solito paga il
// capofamiglia, ma ciascuno può versare una parte e il conto resta uno solo).
// - Accanto a «Incassa», solo per un nucleo che deve pagare: importo, chi versa (tutti quelli del nucleo), come.
// - Senza importo o metodo, o con più del residuo, non parte niente.
// - Alla funzione collect_part vanno capofamiglia, chi versa, importo, il residuo che si vedeva e il metodo.
// - Chi ha versato più della sua quota in un nucleo che deve ancora pagare non è «a credito»: ha versato per il nucleo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  const collected = [];
  const member = (id, last_name, first_name, payer_id, total, paid) => ({ id, last_name, first_name, payer_id, card_number: "3", total, paid,
    balance: total - paid, payment_method: null });
  const household = (head_id, last_name, total, paid) => ({ head_id, last_name, first_name: "MARIO", enrolled_at: "2026-10-01",
    household_balance: total - paid, household_total: total, household_paid: paid, dependents_count: 1 });
  FAKE.risposta = (t, r) => {
    if (t === "rpc:collect_part") { collected.push(r.parametri); return 70; }
    if (t === "households") return [household("M", "ROSSI", 200, 80), household("S", "VERDI", 50, 50)];
    if (t === "members" && r.filtri.some((f) => f[0] === "in" && f[1] === "payer_id")) return [member("L", "ROSSI", "LUCA", "M", 0, 30)];
    if (t === "members") return [member("M", "ROSSI", "MARIO", null, 200, 50), member("S", "VERDI", "MARIO", null, 50, 50)];
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => (node?.textContent || "").replace(/\s+/g, " ").trim();

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${String(why).slice(0, 200)})`}`);
    try {
      await wait(500);
      const buttons = [...document.querySelectorAll("button[data-parte]")];
      test("pulsante", buttons.length === 1 && text(buttons[0]) === "Incassa una parte" && Boolean(document.querySelector('button[data-chiedi="M"]')), `${buttons.length} pulsanti`);
      const row = text(document.querySelector('tr[data-socio="L"]'));
      test("perIlNucleo", /per il nucleo/.test(row) && !/a credito/i.test(row), row);

      buttons[0].click(); await wait(100);
      const box = document.querySelector(".riga-aperta");
      const [amount, who, how] = [box.querySelector("input[type=number]"), ...box.querySelectorAll("select")];
      test("chiVersa", [...who.options].map((o) => `${o.value}:${text(o)}`).join("|") === "M:ROSSI MARIO|L:ROSSI LUCA" && how.value === ""
        && [...how.options].filter((o) => o.value).map((o) => o.value).join("|") === "contanti|bonifico|pos|satispay", `${[...who.options].map(text)} / ${[...how.options].map(text)}`);
      test("etichette", [amount, who, how].every((c) => box.querySelector(`label[for="${c.id}"]`)), "campo senza etichetta");

      const go = async () => { box.querySelector("[data-salva]").click(); await wait(200); };
      who.value = "L"; how.value = "contanti";
      await go();
      test("senzaImporto", !collected.length && amount.classList.contains("campo-errore"), JSON.stringify(collected));
      amount.value = "121"; await go();
      test("oltreIlResiduo", !collected.length && /120,00/.test(el("statusToast")?.textContent || ""), `${JSON.stringify(collected)} ${el("statusToast")?.textContent}`);
      amount.value = "50"; how.value = ""; await go();
      test("senzaMetodo", !collected.length, JSON.stringify(collected));
      how.value = "contanti"; await go();
      test("incassa", collected.length === 1 && JSON.stringify(collected[0]) === JSON.stringify({ head_id: "M", member_id: "L", amount: 50, expected: 120, method: "contanti" }), JSON.stringify(collected));
      test("chiuso", !document.querySelector(".riga-aperta") && /50,00/.test(el("statusToast")?.textContent || "") && /LUCA/.test(el("statusToast")?.textContent || ""), el("statusToast")?.textContent);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 160)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
