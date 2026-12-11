// PAGINA: admin.html
// RUOLO: superadmin
// Pagamenti sulla copia con la migrazione della 3.34.0 (MIGRAZIONE=supabase/migration/metodo-pagamento-2026-12-11.sql):
// «Incassa» su un nucleo vero chiede «Pagato con», si sceglie Satispay e si conferma. Dopo l'incasso il nucleo è
// saldato, i soci che pagavano hanno payment_method «satispay» letto dal database, chi aveva solo un credito no, e
// la tabella scrive «con Satispay». Il risultato riporta solo numeri e vero/falso.
{
  const errors = [];
  window.addEventListener("error", (e) => errors.push(e.message));
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const head = EXPECTED.capo;
    const button = document.querySelector(`[data-chiedi="${CSS.escape(head || "")}"]`);
    test("nucleo", Boolean(head && button), head ? "pulsante Incassa non trovato" : "nessun nucleo da incassare nella copia");
    button?.click();
    await wait(2000);
    const dialog = document.querySelector("#finestraDomanda[open]");
    const radios = [...(dialog?.querySelectorAll('input[name="sceltaDomanda"]') || [])];
    test("scelta", radios.length === 3 && radios.every((x) => !x.checked), `${radios.length} opzioni`);
    radios.find((x) => x.value === "satispay")?.click();
    dialog?.querySelector("[data-si]")?.click();
    await wait(4000);
    const { data, error } = await sb.from("members").select("payment_method, balance").or(`id.eq.${head},payer_id.eq.${head}`);
    if (error) throw error;
    const payers = data.filter((m) => m.payment_method === "satispay").length;
    test("saldato", data.every((m) => Number(m.balance) === 0), "un socio del nucleo ha ancora un saldo");
    test("metodo", payers === EXPECTED.pagano, `${payers} con satispay contro ${EXPECTED.pagano}`);
    test("creditoSenza", data.filter((m) => m.payment_method === null).length >= EXPECTED.acredito, "metodo su chi aveva un credito");
    // Saldato, il nucleo esce da «Solo nuclei da incassare o a credito»: si mostrano tutti.
    el("soloInsoluti").checked = false;
    el("soloInsoluti").dispatchEvent(new Event("change", { bubbles: true }));
    await wait(1500);
    const cell = document.querySelector(`tr[data-socio="${CSS.escape(head)}"] td[data-etichetta="Già versato"]`);
    test("tabella", /con Satispay/.test(cell?.textContent || ""), cell ? "manca «con Satispay»" : "riga non trovata");
    test("senzaErrori", !errors.length, errors.join(" / ").slice(0, 160));
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 150)})`; } }, 4000));
}
