// Soci (index.html), dalla 3.34.0 (richiesta dell'11/12/2026): come ha pagato il socio.
// - Accanto all'acconto la scelta «Pagato con»: Contanti, Bonifico, POS (dalla 3.34.1) o Satispay, vuota di partenza.
// - Un versamento nuovo (acconto più alto di quello salvato; per un socio nuovo, più di zero) senza metodo non si
//   salva: messaggio, nessuna domanda.
// - Col metodo scelto la domanda lo riporta («Pagato con POS») e la scrittura manda payment_method.
// - Una scheda con un pagamento di prima, senza metodo, si risalva senza sceglierlo se l'acconto non cambia; se
//   l'acconto sale il metodo serve.
// - Il metodo salvato si rilegge aprendo la scheda; se poi l'acconto sale (un versamento nuovo) la scelta torna vuota,
//   perché il nuovo versamento può essere fatto in un altro modo. Scelto di nuovo, resta.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const PRICE_LIST = [{ category: "TESSERA", name: "TESSERA ORDINARIA - REALE MUTUA NEVE", price: 40, min_role: "utente" }];
  const written = [];
  const OLD = { id: "V1", last_name: "VECCHIO", first_name: "PAGAMENTO", phone: "3330000000", total: 40, paid: 40,
    card_type: "TESSERA ORDINARIA - REALE MUTUA NEVE", card_number: "48",
    payment_method: null, updated_at: "1", enrolled_at: "2026-10-01T00:00:00Z" };
  FAKE.risposta = (t, r) => {
    const writing = r.filtri.find((f) => ["insert", "update", "upsert"].includes(f[0]));
    if (writing) {
      if (t === "members") written.push(writing[1]);
      return [{ id: "NUOVO", updated_at: "2" }];
    }
    if (t === "prices") return PRICE_LIST;
    const byId = r.filtri.find((f) => f[0] === "eq" && f[1] === "id");
    if (t === "members" && byId?.[2] === "V1") return [OLD];
    if (t === "members" && byId?.[2] === "B1") return [{ ...OLD, id: "B1", payment_method: "bonifico" }];
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const question = () => document.querySelector("#finestraDomanda");
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const toast = () => text(document.getElementById("statusToast"));
  const deposit = (v) => { el("f_acconto").value = v; el("f_acconto").dispatchEvent(new Event("input")); };

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const choice = document.getElementById("f_metodo_pagamento");
    const options = [...(choice?.options || [])].map((o) => `${o.value}:${o.textContent.trim()}`);
    test("scelta", choice && options.slice(1).join("|") === "contanti:Contanti|bonifico:Bonifico|pos:POS|satispay:Satispay"
      && choice.value === "" && /Pagato con/.test(text(document.querySelector('label[for="f_metodo_pagamento"]'))),
      options.join("|") || "manca #f_metodo_pagamento");

    el("f_cognome").value = "Prova"; el("f_nome").value = "Metodo"; el("f_telefono").value = "333";
    el("f_numero_tessera").value = "47";
    [...el("f_tipologia_tessera").querySelectorAll("input")][0].click();
    await wait(300);
    deposit(40);
    await save(); await wait(400);
    test("serveIlMetodo", !question() && /contanti, bonifico, POS o Satispay/.test(toast()), question() ? "è comparsa la domanda" : `«${toast()}»`);

    if (choice) choice.value = "pos";
    await save(); await wait(400);
    test("nellaDomanda", /Pagato con\s*POS/.test(text(question())), text(question()).slice(0, 160));
    question()?.querySelector("[data-si]")?.click();
    await wait(800);
    test("scritto", written[0]?.payment_method === "pos", JSON.stringify(written[0]?.payment_method));

    // Pagamento di prima, senza metodo: acconto uguale, si risalva senza sceglierlo.
    resetForm();
    await loadMember("V1"); await wait(300);
    await save(); await wait(400);
    test("vecchioSenzaMetodo", Boolean(question()) && choice?.value === "", question() ? `metodo «${choice?.value}»` : `«${toast()}»`);
    question()?.querySelector("[data-no]")?.click();
    deposit(60);
    await save(); await wait(400);
    test("vecchioVersaAncora", !question() && /contanti, bonifico, POS o Satispay/.test(toast()), question() ? "è comparsa la domanda" : `«${toast()}»`);

    resetForm();
    await loadMember("B1"); await wait(300);
    test("riletto", choice?.value === "bonifico", `«${choice?.value}»`);
    deposit(60);
    test("nuovoVersamentoSvuota", choice?.value === "", `«${choice?.value}»`);
    if (choice) { choice.value = "contanti"; choice.dispatchEvent(new Event("change")); }
    deposit(70);
    test("sceltaResta", choice?.value === "contanti", `«${choice?.value}»`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 500));
}
