// Soci (index.html): chi è già coperto non sceglie la tessera.
// - La presciistica comprende la tessera: con lei la tessera non è obbligatoria, e la
//   presciistica «solo corso» (riservata a chi è coperto dalla famiglia) non si vede.
// - O la tessera o l'agevolazione famiglia: scelta l'una, l'altra si svuota.
//   L'agevolazione costa quota + persone × assicurazione (il finto dà già card_price).
// - Il capofamiglia con l'agevolazione vede quante persone ci sono nel nucleo;
//   la sua presciistica è solo il corso (50).
// - Un familiare a carico di un capofamiglia con l'agevolazione è coperto: tessera
//   non obbligatoria; se il nucleo è già pieno, senza tessera non si salva.
// - L'agevolazione la sceglie solo il capofamiglia.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const PRICE_LIST = [
    { category: "TESSERA", name: "TESSERA ORDINARIA - REALE MUTUA NEVE", price: 40, insurance: "BASE", people: null, min_role: "utente" },
    { category: "TESSERA", name: "SOLO TESSERA - NO ASSICURAZIONE", price: 20, insurance: null, people: null, min_role: "utente" },
    { category: "FAMIGLIA", name: "3 PERSONE CON ASSICURAZIONE", price: 110, insurance: "BASE", people: 3, min_role: "utente" },
    { category: "FAMIGLIA", name: "3 PERSONE SENZA ASSICURAZIONE", price: 50, insurance: null, people: 3, min_role: "utente" },
    { category: "PRESCIISTICA", name: "CORSO PRESCIISTICA", price: 70, insurance: null, course_only: false, people: null, min_role: "utente" },
    { category: "PRESCIISTICA", name: "CORSO PRESCIISTICA - FAMIGLIA", price: 50, insurance: null, course_only: true, people: null, min_role: "utente" },
  ];
  const member = (id, surname, nome, extra = {}) => ({ id, last_name: surname, first_name: nome, updated_at: "1",
    enrolled_at: "2026-10-14", paid: 0, total: 0, total_manual: false, card_type: null, family_discount: null, payer_id: null, ...extra });
  const MEMBERS = {
    CAPO: member("CAPO", "ROSSI", "MARIO", { family_discount: "3 PERSONE CON ASSICURAZIONE", total: 110 }),
    CAPO2: member("CAPO2", "VERDI", "LUCA", { family_discount: "3 PERSONE CON ASSICURAZIONE", total: 110 }),
  };
  const NUCLEI = {
    CAPO: [member("F1", "ROSSI", "ANNA", { payer_id: "CAPO" })],
    CAPO2: [member("F2", "VERDI", "ELIO", { payer_id: "CAPO2" }), member("F3", "VERDI", "IDA", { payer_id: "CAPO2" })],
  };
  const FAMILY_FEE = { category: "FAMIGLIA", name: "3 PERSONE SENZA POLIZZA", price: 50, people: 3 };
  const JOLLY = { pass_id: "JOLLY5", pass_type: "5 GITE JOLLY", day: "JOLLY", trips_total: 5, trips_used: 0, trips_left: 5, price: 100 };
  let freshPrices = false;
  let capoPasses = [JOLLY];
  const saved = [];
  const removed = [];
  const messages = [];

  FAKE.risposta = (t, r) => {
    const writing = r.filtri.find((f) => f[0] === "insert" || f[0] === "update");
    if (t === "members" && writing) { saved.push(writing[1]); return [{ id: "NUOVO", updated_at: "2" }]; }
    if (t === "prices") return freshPrices ? [...PRICE_LIST, FAMILY_FEE] : PRICE_LIST;
    if (t === "member_passes" && r.filtri.some((f) => f[0] === "delete")) removed.push(r.filtri.find((f) => f[0] === "in")?.[2]);
    if (t === "insurances") return [{ code: "BASE", name: "REALE MUTUA NEVE", price: 20 }, { code: "SPORT", name: "REALE TOTAL SPORT", price: 45 }];
    const eq = (field) => r.filtri.find((f) => f[0] === "eq" && f[1] === field)?.[2];
    if (t === "pass_status" && eq("member_id") === "CAPO") return capoPasses;
    if (t === "members" && eq("payer_id")) return NUCLEI[eq("payer_id")] || [];
    if (t === "members" && eq("id")) return MEMBERS[eq("id")] ? [MEMBERS[eq("id")]] : [];
    return [];
  };

  const choose = (group, item) =>
    [...el(group).querySelectorAll("input")].find((r) => r.dataset.nome === item || r.value === item).click();
  const fill = () => { el("f_cognome").value = "Prova"; el("f_nome").value = "Uno"; el("f_telefono").value = "333"; };
  const cards = () => [...el("f_tipologia_tessera").querySelectorAll("input")];
  const requiredCard = () => cards().some((r) => r.required);
  // Quello che si vede (display), non solo l'attributo hidden: le classi di Bulma lo battevano.
  const visible = (item) => getComputedStyle(el("f_presciistica").querySelector(`input[data-nome="${item}"]`).closest("label")).display !== "none";
  const note = () => el("notaFamiglia");
  const visibleNote = () => getComputedStyle(note()).display !== "none";
  const last = () => saved[saved.length - 1] || {};

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    if (!note() || typeof choosePayer !== "function") {
      document.title = `RISULTATO base=NO(manca #notaFamiglia o scegliPagante())`;
      return;
    }
    showToast = (text) => messages.push(text);

    // 1. Presciistica con l'assicurazione proposta (la Base), senza tessera.
    choose("f_presciistica", "CORSO PRESCIISTICA");
    test("presciSenzaTessera", !requiredCard() && individualTotal() === 90 && !visible("CORSO PRESCIISTICA - FAMIGLIA"),
      `tessera obbligatoria ${requiredCard()}, totale ${individualTotal()}, solo corso visibile ${visible("CORSO PRESCIISTICA - FAMIGLIA")}`);
    choose("f_presciistica", "");
    test("senzaNienteObbligatoria", requiredCard(), "senza presciistica né agevolazione la tessera non è obbligatoria");

    // 2. O la tessera o l'agevolazione.
    choose("f_tipologia_tessera", "TESSERA ORDINARIA - REALE MUTUA NEVE");
    choose("f_agevolazioni_famiglia", "3 PERSONE CON ASSICURAZIONE");
    test("agevolazioneTogliTessera", !cards().some((x) => x.checked) && !requiredCard() && individualTotal() === 110,
      `tessera scelta ${cards().some((x) => x.checked)}, totale ${individualTotal()}`);
    test("capoNucleo", visibleNote() && note().textContent.includes("1 persona") && note().textContent.includes("ne prevede 3"),
      `nota «${note().textContent.trim()}»`);
    test("capoSoloCorso", visible("CORSO PRESCIISTICA - FAMIGLIA") && !visible("CORSO PRESCIISTICA"),
      `solo corso ${visible("CORSO PRESCIISTICA - FAMIGLIA")}, con assicurazione ${visible("CORSO PRESCIISTICA")}`);
    choose("f_presciistica", "CORSO PRESCIISTICA - FAMIGLIA");
    test("capoTotale", individualTotal() === 160, `totale ${individualTotal()}`);
    // Coperto dalla famiglia l'assicurazione c'è già: la scelta della presciistica non si propone.
    const insuranceBox = el("f_assicurazione_presciistica");
    test("capoSenzaScelta", insuranceBox && getComputedStyle(insuranceBox).display === "none", "la scelta dell'assicurazione si vede anche al capofamiglia");
    fill();
    await write();
    test("capoSalva", last().card_type === null && last().family_discount === "3 PERSONE CON ASSICURAZIONE" && last().total === 160
      && last().preski_insurance === null,
      `tessera ${last().card_type}, agevolazione ${last().family_discount}, totale ${last().total}, assicurazione ${last().preski_insurance}`);
    choose("f_presciistica", "");
    choose("f_tipologia_tessera", "TESSERA ORDINARIA - REALE MUTUA NEVE");
    test("tesseraTogliAgevolazione", !selectedName("f_agevolazioni_famiglia") && individualTotal() === 40,
      `agevolazione ${selectedName("f_agevolazioni_famiglia")}, totale ${individualTotal()}`);

    // 3. Capofamiglia aperto: nel nucleo lui e un familiare.
    await loadMember("CAPO");
    test("capoAperto", visibleNote() && note().textContent.includes("2 persone"), `nota «${note().textContent.trim()}»`);

    // 4. Familiare a carico di ROSSI (nucleo: ROSSI e ANNA, c'è posto).
    resetForm();
    await choosePayer("CAPO", "ROSSI MARIO");
    test("figlioCoperto", !requiredCard() && visibleNote() && note().textContent.includes("ROSSI MARIO") && individualTotal() === 0,
      `tessera obbligatoria ${requiredCard()}, nota «${note().textContent.trim()}», totale ${individualTotal()}`);
    choose("f_presciistica", "CORSO PRESCIISTICA - FAMIGLIA");
    test("figlioSoloCorso", individualTotal() === 50 && !visible("CORSO PRESCIISTICA"), `totale ${individualTotal()}`);
    choose("f_agevolazioni_famiglia", "3 PERSONE SENZA ASSICURAZIONE");
    fill();
    messages.length = 0;
    const before = saved.length;
    await save();
    test("agevolazioneSoloCapo", saved.length === before && messages.some((m) => m.includes("capofamiglia")),
      `salvato ${saved.length > before}, messaggi ${messages.join(" / ")}`);

    // 5. Familiare a carico di VERDI: nel nucleo già in 3, senza tessera non si salva.
    resetForm();
    await choosePayer("CAPO2", "VERDI LUCA");
    fill();
    messages.length = 0;
    const before2 = saved.length;
    await save();
    test("nucleoPieno", requiredCard() && saved.length === before2 && messages.some((m) => m.includes("nucleo")),
      `tessera obbligatoria ${requiredCard()}, salvato ${saved.length > before2}, messaggi ${messages.join(" / ")}`);

    // La scheda è stata aggiornata dopo il caricamento del listino nella pagina.
    // Rimuovere il Jolly deve lasciare la tessera e i 50 euro già versati.
    MEMBERS.CAPO.family_discount = FAMILY_FEE.name;
    MEMBERS.CAPO.total = 150;
    MEMBERS.CAPO.paid = 50;
    MEMBERS.CAPO.payment_method = "contanti";
    NUCLEI.CAPO.push(member("F4", "ROSSI", "IDA", { payer_id: "CAPO" }));
    freshPrices = true;
    await loadMember("CAPO");
    test("tesseraListinoAggiornato", selectedName("f_agevolazioni_famiglia") === FAMILY_FEE.name
      && individualTotal() === 150, `tessera ${selectedName("f_agevolazioni_famiglia")}, totale ${individualTotal()}`);
    const remove = [...document.querySelectorAll("button")].find((b) => b.textContent === "Rimuovi");
    remove?.click();
    test("soloJolly", selectedName("f_agevolazioni_famiglia") === FAMILY_FEE.name && individualTotal() === 50
      && el("v_saldo").textContent === fmt(0), `tessera ${selectedName("f_agevolazioni_famiglia")}, totale ${individualTotal()}`);
    await save();
    document.querySelector("#finestraDomanda [data-si]")?.click();
    await new Promise((resolve) => setTimeout(resolve, 300));
    test("salvaSenzaJolly", last().family_discount === FAMILY_FEE.name && last().card_type === null
      && last().total === 50 && last().paid === 50 && removed.at(-1)?.includes(JOLLY.pass_id),
      `tessera ${last().family_discount}, totale ${last().total}, versato ${last().paid}, rimossi ${removed}`);

    Object.assign(MEMBERS.CAPO, last());
    capoPasses = [];
    await loadMember("CAPO");
    await save();
    document.querySelector("#finestraDomanda [data-si]")?.click();
    await new Promise((resolve) => setTimeout(resolve, 300));
    test("riapriSenzaSovrapprezzo", last().family_discount === FAMILY_FEE.name && last().total === 50 && last().paid === 50,
      `tessera ${last().family_discount}, totale ${last().total}, versato ${last().paid}`);

    // Un riferimento assente anche dal listino aggiornato non può diventare «Nessuna».
    MEMBERS.CAPO.family_discount = "AGEVOLAZIONE NON DISPONIBILE";
    messages.length = 0;
    await loadMember("CAPO");
    test("listinoSenzaAgevolazione", !el("f_id").value && messages.some((m) => m.includes("non è nel listino")),
      `scheda ${el("f_id").value}, messaggi ${messages.join(" / ")}`);

    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
