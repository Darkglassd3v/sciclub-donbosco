// Registra soci (index.html), la famiglia (dalla 3.48.0, richiesta del 2/1/2027: chi registrava doveva scegliere
// l'agevolazione in alto e il familiare che paga in fondo, e non si capiva).
// - Una sola domanda in cima a Tessera, «Come si tessera?»: Da solo (la tessera), Capofamiglia (l'agevolazione),
//   Familiare di… (si cerca lì il capofamiglia, niente tessera da scegliere). In Pagamento la scelta non c'è più.
// - Cambiando risposta si toglie quello che non vale più; quello che un socio ha già salvato resta in vista.
// - Salvato un capofamiglia o un familiare: «1 di 3 registrati» e «Registra un familiare», che apre una scheda già
//   collegata con cognome, residenza, telefono ed email. Lo stesso dalla scheda del capofamiglia.
// - Il familiare già in archivio, aperto dalla finestra dei doppioni, resta collegato.
// - In fondo totale e residuo sono della famiglia anche sulla scheda di un figlio; l'acconto dice di chi è.
// - Quello che si salva non cambia: agevolazione, capofamiglia, acconto e metodo nelle stesse colonne.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const TRE = "3 PERSONE CON ASSICURAZIONE", ORDINARIA = "TESSERA ORDINARIA";
  const PRICE_LIST = [
    { category: "TESSERA", name: ORDINARIA, price: 40, insurance: "BASE", people: null, min_role: "utente" },
    { category: "FAMIGLIA", name: TRE, price: 110, insurance: "BASE", people: 3, min_role: "utente" },
  ];
  const member = (id, last_name, first_name, extra = {}) => ({ id, last_name, first_name, updated_at: "1", enrolled_at: "2026-10-14",
    paid: 0, total: 0, balance: 0, total_manual: false, card_type: null, family_discount: null, payer_id: null, ...extra });
  const DB = [
    member("PIENO", "VERDI", "ELIO", { family_discount: TRE, total: 110 }),
    member("P1", "VERDI", "ANNA", { payer_id: "PIENO" }), member("P2", "VERDI", "IDA", { payer_id: "PIENO" }),
    member("P3", "VERDI", "UGO", { payer_id: "PIENO", card_type: ORDINARIA, total: 40, paid: 40, payment_method: "pos", card_number: "9" }),
    member("ARCHIVIO", "ROSSI", "SARA", { enrolled_at: null, city: "ALBA" }),
  ];
  const saved = [];
  const messages = [];
  const HOME = { address: "VIA ROMA 3", city: "ASTI", province: "AT", postal_code: "14100", phone_prefix: "+39", phone: "3330000000", email: "famiglia@example.com" };
  FAKE.risposta = (t, r) => {
    if (t === "prices") return PRICE_LIST;
    if (t === "insurances") return [{ code: "BASE", name: "REALE NEVE", price: 20 }];
    if (t === "rpc:search_members") return DB.filter((m) => m.family_discount);
    if (t !== "members") return [];
    const write = r.filtri.find((f) => f[0] === "insert" || f[0] === "update");
    const eq = (field) => r.filtri.find((f) => f[0] === "eq" && f[1] === field)?.[2];
    if (write) {
      saved.push(write[1]);
      const old = DB.find((m) => m.id === eq("id"));
      const row = { ...(old || {}), ...write[1], updated_at: "2" };
      row.balance = row.total - row.paid;
      if (old) Object.assign(old, row); else DB.push(row);
      return [row];
    }
    const payers = r.filtri.find((f) => f[0] === "in" && f[1] === "payer_id")?.[2];
    if (payers) return DB.filter((m) => payers.includes(m.payer_id));
    if (eq("payer_id")) return DB.filter((m) => m.payer_id === eq("payer_id"));
    if (eq("id")) return DB.filter((m) => m.id === eq("id")).map((m) => ({ ...m, payer: DB.find((p) => p.id === m.payer_id) || null }));
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const shown = (node) => Boolean(node) && node.getClientRects().length > 0;
  const text = (node) => (node?.textContent || "").replace(/\s+/g, " ").trim();
  const way = (label) => [...document.querySelectorAll("#sez-tessera input[name=chiPaga]")].find((x) => text(x.closest("label")) === label);
  const choose = (group, name) => [...el(group).querySelectorAll("input")].find((x) => x.dataset.nome === name).click();
  const last = () => saved.at(-1) || {};
  const write_ = async () => { await save(); document.querySelector("#finestraDomanda [data-si]")?.click(); await wait(400); };
  const fill = (first) => { el("f_nome").value = first; el("f_nome").dispatchEvent(new Event("input", { bubbles: true })); };
  const next = () => [...document.querySelectorAll("button")].find((b) => text(b) === "Registra un familiare" && shown(b));
  const bar = () => `${text(el("l_totale"))} ${el("v_totale").textContent} ${text(el("l_saldo"))} ${el("v_saldo").textContent}`;

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${String(why).slice(0, 200)})`}`);
    try {
      await wait(300);
      showToast = (t) => messages.push(t);

      // 1. La domanda.
      const labels = [...document.querySelectorAll("#sez-tessera input[name=chiPaga]")].map((x) => text(x.closest("label")));
      test("domanda", labels.join("|") === "Da solo|Capofamiglia|Familiare di…" && /Come si tessera\?/.test(text(el("sez-tessera"))), labels.join("|") || "nessuna scelta in Tessera");
      test("unaSola", !document.querySelector("#sez-pagamento input[name=chiPaga]") && !/A carico d/.test(text(el("memberForm"))), "la scelta è ancora nel Pagamento");
      test("daSolo", way("Da solo")?.checked && shown(el("f_tipologia_tessera")) && !shown(el("f_agevolazioni_famiglia")) && !shown(el("payerSection")),
        `tessera ${shown(el("f_tipologia_tessera"))}, agevolazione ${shown(el("f_agevolazioni_famiglia"))}`);

      // 2. Il capofamiglia: solo l'agevolazione, obbligatoria.
      choose("f_tipologia_tessera", ORDINARIA);
      way("Capofamiglia").click(); await wait(50);
      test("capo", shown(el("f_agevolazioni_famiglia")) && !shown(el("f_tipologia_tessera")) && !selectedName("f_tipologia_tessera") && individualTotal() === 0,
        `agevolazione ${shown(el("f_agevolazioni_famiglia"))}, tessera ${selectedName("f_tipologia_tessera")}, totale ${individualTotal()}`);
      test("senzaNessuna", !shown(el("f_agevolazioni_famiglia").querySelector('input[data-nome=""]')), "al capofamiglia si propone «Nessuna»");
      el("f_cognome").value = "Rossi"; fill("Mario");
      Object.entries({ f_indirizzo: HOME.address, f_citta: HOME.city, f_provincia: HOME.province, f_cap: HOME.postal_code, f_telefono: HOME.phone, f_email: HOME.email })
        .forEach(([id, v]) => { el(id).value = v; });
      await write_();
      test("agevolazioneObbligatoria", !saved.length && messages.some((m) => /agevolazione/i.test(m)), `salvati ${saved.length}, ${messages.join(" / ")}`);
      choose("f_agevolazioni_famiglia", TRE);
      test("versatoDa", /Versato da MARIO/.test(text(document.querySelector("label[for=f_acconto]"))), text(document.querySelector("label[for=f_acconto]")));
      el("f_acconto").value = "60"; el("f_acconto").dispatchEvent(new Event("input", { bubbles: true }));
      el("f_metodo_pagamento").value = "contanti";
      await write_();
      test("capoSalvato", saved.length === 1 && last().family_discount === TRE && last().card_type === null && last().payer_id === null
        && last().total === 110 && last().paid === 60 && last().payment_method === "contanti", JSON.stringify(last()));
      const headId = last().id;

      // 3. Dopo il salvataggio: quanti ne mancano, e il prossimo.
      test("unoDiTre", /1 di 3 registrati/.test(text(el("famigliaInCorso"))) && shown(el("famigliaInCorso")) && Boolean(next()), text(el("famigliaInCorso")));
      next().click(); await wait(400);
      const copied = ["f_cognome", "f_indirizzo", "f_citta", "f_provincia", "f_cap", "f_telefono", "f_email"].map((id) => el(id).value).join("|");
      test("copiati", copied === "ROSSI|VIA ROMA 3|ASTI|AT|14100|3330000000|famiglia@example.com" && !el("f_nome").value && !el("f_id").value, copied);
      test("collegato", way("Familiare di…").checked && el("f_payer_id").value === headId && el("f_payerDisplay").value === "ROSSI MARIO"
        && shown(el("payerSection")) && !shown(el("f_tipologia_tessera")) && !shown(el("f_agevolazioni_famiglia")), `${el("f_payer_id").value} ${el("f_payerDisplay").value}`);
      test("intatta", !modified(), "la scheda appena aperta risulta già modificata");
      const space = (s) => s.replace(/\s/g, " ");
      test("barraFamiglia", space(bar()) === space(`Totale famiglia ${fmt(110)} Residuo ${fmt(50)}`), bar());

      // 4. Il figlio versa una parte: resta della famiglia, non un credito.
      fill("Luca");
      test("versatoDaLuca", /Versato da LUCA/.test(text(document.querySelector("label[for=f_acconto]"))), text(document.querySelector("label[for=f_acconto]")));
      el("f_acconto").value = "30"; el("f_acconto").dispatchEvent(new Event("input", { bubbles: true }));
      test("nonACredito", space(bar()) === space(`Totale famiglia ${fmt(110)} Residuo ${fmt(20)}`), bar());
      el("f_metodo_pagamento").value = "satispay";
      await save();
      test("conferma", /Totale del nucleo/.test(text(document.querySelector(".pagamento-conferma"))) && text(document.querySelector(".pagamento-conferma")).includes("20,00"),
        text(document.querySelector(".pagamento-conferma")));
      document.querySelector("#finestraDomanda [data-si]")?.click(); await wait(400);
      test("figlioSalvato", saved.length === 2 && last().payer_id === headId && last().family_discount === null && last().card_type === null
        && last().total === 0 && last().paid === 30 && last().payment_method === "satispay" && last().last_name === "ROSSI", JSON.stringify(last()));
      test("dueDiTre", /2 di 3 registrati/.test(text(el("famigliaInCorso"))), text(el("famigliaInCorso")));

      // 5. La scheda del capofamiglia: lo stesso conteggio e lo stesso pulsante.
      await loadMember(headId);
      test("spariscePrimaScheda", !shown(el("famigliaInCorso")), "il riquadro resta aprendo un'altra scheda");
      test("schedaCapo", way("Capofamiglia").checked && shown(el("familyPanel")) && /2 di 3 registrati/.test(text(el("familyPanel"))) && Boolean(next())
        && /30,00 per il nucleo/.test(text(el("familyPanel"))) && !/a credito/.test(text(el("familyPanel"))), text(el("familyPanel")).slice(0, 200));
      test("barraCapo", space(bar()) === space(`Totale famiglia ${fmt(110)} Residuo ${fmt(20)}`), bar());

      // 6. Il familiare già in archivio resta collegato alla famiglia.
      next().click(); await wait(400);
      showDuplicates([{ ...DB.find((m) => m.id === "ARCHIVIO") }]);
      el("dlgDoppioniElenco").querySelector("button[data-id]").click(); await wait(500);
      test("archivioCollegato", el("f_id").value === "ARCHIVIO" && el("f_payer_id").value === headId && el("f_citta").value === "ALBA", `${el("f_id").value} ${el("f_payer_id").value} ${el("f_citta").value}`);
      await write_();
      test("archivioSalvato", last().payer_id === headId && last().first_name === "SARA" && last().total === 0, JSON.stringify(last()));
      test("completa", /3 di 3 registrati/.test(text(el("famigliaInCorso"))) && !next(), text(el("famigliaInCorso")));

      // 7. Famiglia piena: la tessera propria, come prima.
      way("Familiare di…").click();
      await choosePayer("PIENO", "VERDI ELIO"); await wait(100);
      test("piena", shown(el("f_tipologia_tessera")) && [...el("f_tipologia_tessera").querySelectorAll("input")].some((x) => x.required), "a famiglia piena la tessera non si vede");
      way("Da solo").click(); await wait(50);
      test("tornaDaSolo", !el("f_payer_id").value && !householdHead && !shown(el("payerSection")), el("f_payer_id").value);

      // 8. Chi ha già la tessera sua con un capofamiglia: si apre e si risalva uguale.
      await loadMember("P3");
      test("tesseraSuaInVista", way("Familiare di…").checked && shown(el("f_tipologia_tessera")) && selectedName("f_tipologia_tessera") === ORDINARIA, selectedName("f_tipologia_tessera"));
      await write_();
      test("risalvataUguale", last().card_type === ORDINARIA && last().payer_id === "PIENO" && last().total === 40 && last().paid === 40 && last().payment_method === "pos", JSON.stringify(last()));
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 160)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
