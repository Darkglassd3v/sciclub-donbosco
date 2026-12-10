// Bilancio (bilancio.html), dalla 3.32.0: modificare un movimento già registrato (richiesta del 10/12/2026). Prima si
// poteva solo eliminarlo e riscriverlo, perdendo la fattura allegata.
// - Ogni riga di movimento ha «Modifica» (le righe dei gruppi per post e dei rimborsi no): il modulo in alto si riempie
//   coi dati del movimento, dice quale si sta modificando, il pulsante diventa «Salva le modifiche» e compare
//   «Annulla la modifica».
// - Salvando si aggiorna quel movimento (update con id), non se ne aggiunge uno nuovo; poi il modulo torna ad «Aggiungi».
// - Una voce che non è più nell'elenco delle voci, o un post che non è fra quelli proposti, restano quelli: salvare
//   non li cambia di nascosto.
// - Un'entrata nasconde «Anticipata da»; il contributo chiede chi lo versa.
// - Una fattura scelta durante la modifica si allega a quel movimento.
// - Se il movimento non c'è più (eliminato da un'altra parte) lo si dice, invece di «Movimento modificato».
// - Annulla riporta il modulo vuoto senza scrivere nulla.
// - Review: finita la modifica, la voce e il post aggiunti per quel movimento spariscono dalle tendine (non si devono
//   poter scegliere per un movimento nuovo); eliminando il movimento in modifica il modulo torna ad «Aggiungi».
// - Sul telefono (500 px) i pulsanti della riga restano nello schermo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const SEASON = "2026-09-01T00:00:00+00:00";
  const entry = (id, entry_date, kind, category, quantity, unit_price, extra = {}) => ({ id, season: SEASON, entry_date, kind,
    category, description: null, quantity, unit_price, amount: quantity * unit_price, social_event_id: null, advanced_by_id: null,
    advanced_by: null, refunded_on: null, refund_id: null, created_at: `${entry_date}T10:00:00Z`, ...extra });
  const ENTRIES = [
    entry("E1", "2026-10-20", "USCITA", "Altro", 2, 15,
      { description: "Volantini", social_event_id: "P1", advanced_by_id: "PR", advanced_by: "ROSSI MARIO" }),
    entry("E2", "2026-10-15", "ENTRATA", "Contributo", 1, 250, { description: "BANCA D'ALBA" }),
    // Voce di prima, non più fra quelle proposte, e post non fra quelli della stagione.
    entry("E3", "2026-10-01", "USCITA", "Noleggio", 1, 40, { social_event_id: "PX" }),
  ];
  FAKE.rpc.ledger_social_events = [{ id: "P1", kind: "evento", title: "PRESCIISTICA", event_date: "2026-10-16" }];
  FAKE.rpc.set_ledger_receipt = null;
  const writes = [], rpcs = [];
  let missing = false;
  FAKE.risposta = (t, r) => {
    if (t === "season_balance") return [{ season: SEASON, bank_current: 1000, members_collected: 0, other_income: 250,
      total_collected: 250, expenses: 70, bank_opening: 0, bank_opening_set: true }];
    if (t === "ledger_entries") {
      const writing = r.filtri.find((f) => f[0] === "insert" || f[0] === "update");
      if (writing) {
        writes.push([writing[0], writing[1], r.filtri.filter((f) => f[0] === "eq").map((f) => `${f[1]}=${f[2]}`).join(",")]);
        return missing ? [] : [{ id: writing[0] === "update" ? "E1" : "NUOVO" }];
      }
      return ENTRIES;
    }
    if (t === "ledger_people") return [{ id: "PR", last_name: "ROSSI", first_name: "MARIO" }, { id: "PV", last_name: "VERDI", first_name: "LUCA" }];
    if (t === "ledger_refund_balance") return [{ person_id: "PR", person: "ROSSI MARIO", owed: 30, credit: 0 }];
    return [];
  };
  FAKE.errore = (t, r) => { if (t.startsWith("rpc:")) rpcs.push([t.slice(4), r.parametri]); return null; };
  const BYTES = new WeakMap();
  const makeFile = (body, name, type) => { const f = new File([body], name, { type }); BYTES.set(f, new TextEncoder().encode(body)); return f; };
  const realArrayBuffer = Blob.prototype.arrayBuffer;
  Blob.prototype.arrayBuffer = function () { return BYTES.has(this) ? Promise.resolve(BYTES.get(this).buffer) : realArrayBuffer.call(this); };
  const pick = (input, file) => { const dt = new DataTransfer(); dt.items.add(file); input.files = dt.files; };

  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const row = (id) => document.querySelector(`#elencoMovimenti td[data-id="${id}"]`)?.closest("tr");
  const editOf = (id) => row(id)?.querySelector('button[data-azione="modifica"]');
  const kind = () => document.querySelector("input[name=mTipo]:checked")?.value;
  const cancel = () => el("btnAnnullaModifica");
  const form = () => [kind(), el("mData").value, el("mVoce").value, el("mDescrizione").value, el("mPost").value,
    el("mAnticipata").value, el("mQuantita").value, el("mPrezzo").value].join("|");

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    await wait(400);

    test("pulsante", ["E1", "E2", "E3"].every((id) => text(editOf(id)) === "Modifica"), `riga E1 «${text(row("E1"))}»`);
    if (!editOf("E1")) { document.title = "RISULTATO " + r.join(" "); return; }

    editOf("E1").click();
    await wait(100);
    test("compila", form() === "USCITA|2026-10-20|Altro|Volantini|P1|PR|2|15" && !el("campoAnticipata").hidden
      && /30,00/.test(text(el("mImporto"))), `modulo «${form()}», importo «${text(el("mImporto"))}»`);
    test("inModifica", text(el("btnAggiungi")) === "Salva le modifiche" && cancel() && !cancel().hidden
      && /Modifica del movimento del 20\/10\/2026/.test(text(el("modificaInCorso"))) && !el("modificaInCorso").hidden
      && el("formMovimento").contains(document.activeElement),
      `pulsante «${text(el("btnAggiungi"))}», avviso «${text(el("modificaInCorso"))}», fuoco ${document.activeElement?.id}`);

    el("mPrezzo").value = "20";
    el("mDescrizione").value = "Volantini A5";
    pick(el("mFattura"), makeFile("%PDF-1.4 nuova", "volantini.pdf", "application/pdf"));
    el("formMovimento").requestSubmit();
    await wait(600);
    const update = writes.find((w) => w[0] === "update");
    test("salva", writes.length === 1 && update?.[2] === "id=E1" && update[1].unit_price === 20 && update[1].quantity === 2
      && update[1].description === "Volantini A5" && update[1].social_event_id === "P1" && update[1].advanced_by_id === "PR"
      && update[1].kind === "USCITA" && update[1].category === "Altro" && update[1].entry_date === "2026-10-20",
      JSON.stringify(writes));
    const upload = rpcs.find((x) => x[0] === "set_ledger_receipt")?.[1];
    test("fattura", upload?.entry_id === "E1" && upload?.file_name === "volantini.pdf", JSON.stringify(upload)?.slice(0, 100));
    test("tornaAggiungi", text(el("btnAggiungi")) === "Aggiungi" && cancel()?.hidden && el("modificaInCorso")?.hidden
      && el("mPrezzo").value === "" && el("mDescrizione").value === "" && /modificato/i.test(text(el("statusToast"))),
      `pulsante «${text(el("btnAggiungi"))}», prezzo «${el("mPrezzo").value}», avviso «${text(el("statusToast"))}»`);

    writes.length = 0;
    editOf("E2").click();
    await wait(100);
    test("entrata", kind() === "ENTRATA" && el("campoAnticipata").hidden && el("mDescrizione").value === "BANCA D'ALBA"
      && /Chi versa/.test(text(el("lDescrizione"))), `modulo «${form()}», etichetta «${text(el("lDescrizione"))}»`);
    cancel()?.click();
    await wait(100);
    test("annulla", writes.length === 0 && text(el("btnAggiungi")) === "Aggiungi" && el("mDescrizione").value === ""
      && el("modificaInCorso").hidden && document.activeElement === editOf("E2"),
      `scritture ${writes.length}, pulsante «${text(el("btnAggiungi"))}», fuoco «${text(document.activeElement)}»`);

    editOf("E3").click();
    await wait(100);
    test("valoriTenuti", el("mVoce").value === "Noleggio" && el("mPost").value === "PX", `voce «${el("mVoce").value}», post «${el("mPost").value}»`);
    missing = true;
    el("formMovimento").requestSubmit();
    await wait(600);
    const toast = text(el("statusToast"));
    test("nonTrovato", /non (è più|c'è più|trovato)/i.test(toast) && text(el("btnAggiungi")) === "Salva le modifiche", `avviso «${toast}»`);
    missing = false;
    cancel()?.click();
    await wait(100);
    const voci = [...el("mVoce").options].map((o) => o.value), posts = [...el("mPost").options].map((o) => o.value);
    test("tendinePulite", !voci.includes("Noleggio") && !posts.includes("PX"), `voci «${voci.join(",")}», post «${posts.join(",")}»`);

    editOf("E1").click();
    await wait(100);
    row("E1").querySelector('button[data-azione="chiedi"]').click();
    await wait(100);
    document.querySelector("#finestraDomanda [data-si]")?.click();
    await wait(500);
    test("eliminatoInModifica", text(el("btnAggiungi")) === "Aggiungi" && el("modificaInCorso").hidden && el("mDescrizione").value === "",
      `pulsante «${text(el("btnAggiungi"))}», avviso «${text(el("modificaInCorso"))}»`);

    if (innerWidth <= 600) {
      const outside = [...document.querySelectorAll(".tabella-movimenti *")]
        .filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1).map((x) => text(x).slice(0, 30));
      test("telefono", !outside.length, `fuori dallo schermo: ${outside.join(" | ")}`);
    }
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 500));
}
