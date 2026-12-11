// Soci (index.html): un socio nuovo che è già in archivio non si scrive.
// Scritti cognome, nome e data di nascita (o un codice fiscale completo) si apre una finestra bloccante sopra
// la pagina (non un riquadro in fondo all'Anagrafica, che chi scrive non vede) che chiede se è la stessa persona:
// ogni scheda trovata dice se è iscritta nella stagione in corso; chi non lo è si apre per rinnovarla. Esc chiude senza scartare le schede: premendo Salva la
// finestra torna. «No, è un'altra persona» le scarta e il Salva prosegue con la domanda di conferma.
// write(), chiamata subito prima di scrivere, si ferma anche lei e non manda niente al database.
let writings = 0;

FAKE.risposta = (t, r) => {
  if (r.filtri.some((f) => ["insert", "update", "upsert", "delete"].includes(f[0]))) {
    writings++;
    return [{ id: "NUOVO", updated_at: "2" }];
  }
  // La scheda aperta con «Apri la scheda» (loadMember); solo D1, così il recupero dell'inserimento perso non la trova.
  if (t === "members" && r.filtri.some((f) => f[0] === "eq" && f[1] === "id" && f[2] === "D1")) {
    return [{ id: "D1", last_name: "ROSSI", first_name: "MARIO", birth_date: "1970-05-04", updated_at: "1",
      card_number: "12", enrolled_at: "2026-10-01T10:00:00Z" }];
  }
  if (t === "members" && r.filtri.some((f) => f[0] === "ilike" && f[1] === "tax_code")) {
    return [{ id: "D3", last_name: "BIANCHI", first_name: "ANNA", birth_date: null, tax_code: "BNCNNA80A41A479X", city: null,
      card_number: null, enrolled_at: null }];
  }
  if (t === "members" && r.filtri.some((f) => f[0] === "eq" && f[1] === "name_key")) {
    return [
      { id: "D1", last_name: "ROSSI", first_name: "MARIO", birth_date: "1970-05-04", tax_code: null, city: "ASTI",
        card_number: "12", enrolled_at: "2026-10-01T10:00:00Z" },
      { id: "D2", last_name: "ROSSI", first_name: "MARIO", birth_date: null, tax_code: null, city: "ALBA",
        card_number: null, enrolled_at: null },
    ];
  }
  return [];
};

const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
const esiti = [];
const test = (nome, ok, perche) => esiti.push(`${nome}=${ok ? "ok" : `NO(${perche})`}`);
const finestra = () => document.getElementById("dlgDoppioni");
const aperta = () => Boolean(finestra()?.open);
const domanda = () => Boolean(document.querySelector("dialog.finestra-domanda[open]"));

window.addEventListener("load", () => setTimeout(async () => {
  el("f_cognome").value = "Rossi";
  el("f_nome").value = "Mario";
  el("f_telefono").value = "333";
  el("f_nome").dispatchEvent(new Event("change"));
  await wait(500);
  // Con solo cognome e nome la finestra aspetta la data di nascita: chi scrive non viene interrotto.
  test("aspettaData", !aperta(), "aperta prima della data di nascita");

  el("f_data_nascita").value = "1970-05-04";
  el("f_data_nascita").dispatchEvent(new Event("change"));
  await wait(500);
  const dlg = finestra();
  test("finestra", aperta() && dlg.matches(".finestra:modal"), dlg ? "chiusa o non bloccante" : "manca #dlgDoppioni");
  const testo = dlg?.textContent.replace(/\s+/g, " ") ?? "";
  test("domandaStessa", /è (una di )?quest[ae] person/i.test(testo), testo.slice(0, 80));
  test("iscritto", testo.includes("Iscritto nella stagione in corso, tessera 12"), testo.slice(0, 120));
  test("nonIscritto", testo.includes("Non iscritto nella stagione in corso"), testo.slice(0, 120));
  test("elenco", testo.includes("non compare in Elenco soci"), "manca la riga su Elenco soci");
  const pulsanti = [...(dlg?.querySelectorAll("button[data-id]") ?? [])].map((b) => `${b.dataset.id}:${b.textContent.trim()}`);
  test("pulsanti", pulsanti.join("|") === "D1:Apri la scheda|D2:Apri la scheda e rinnova l'iscrizione", pulsanti.join("|"));
  const nomi = [...(dlg?.querySelectorAll("button[data-id]") ?? [])].map((b) => b.getAttribute("aria-label") || "");
  test("nomeNelPulsante", nomi[0] === "Apri la scheda: ROSSI MARIO" && nomi[1] === "Apri la scheda e rinnova l'iscrizione: ROSSI MARIO",
    nomi.join("|") || "senza aria-label");
  test("fuoco", document.activeElement === dlg?.querySelector("button[data-id]"), `fuoco su ${document.activeElement?.id || document.activeElement?.tagName}`);

  // Esc: chiude e basta. Il Salva riapre la finestra invece di fare la domanda.
  dlg?.close();
  save();
  await wait(500);
  test("escNonScarta", aperta() && !domanda(), domanda() ? "è comparsa la domanda" : "finestra chiusa");

  // write() subito prima di scrivere: finestra di nuovo, nessuna scrittura.
  finestra()?.close();
  await write();
  test("scrivi", aperta() && writings === 0, `scritture ${writings}`);

  // «No, è un'altra persona»: la finestra si chiude e il Salva fa la domanda.
  el("btnAltraPersona")?.click();
  test("altraPersona", !aperta(), "la finestra è rimasta aperta");
  save();
  await wait(500);
  test("domanda", domanda() && !aperta(), "dopo «un'altra persona» il Salva non fa la domanda");

  // Solo il codice fiscale, completo, senza cognome né data: la finestra si apre lo stesso.
  resetForm();
  el("f_codice_fiscale").value = "BNCNNA80A41A479X";
  el("f_codice_fiscale").dispatchEvent(new Event("change"));
  await wait(500);
  test("codiceFiscale", aperta() && finestra().textContent.includes("BIANCHI ANNA"), "nessuna finestra col solo codice fiscale");

  // Un controllo partito prima di aprire una scheda non riapre la finestra sopra la scheda che si carica.
  finestra()?.close();
  resetForm();
  FAKE.ritardo = (t, r) => (r.filtri.some((f) => f[0] === "ilike" && f[1] === "tax_code") ? 400 : 20);
  el("f_codice_fiscale").value = "BNCNNA80A41A479X";
  el("f_codice_fiscale").dispatchEvent(new Event("change"));
  loadMember("D1");
  await wait(800);
  test("rispostaVecchia", el("f_id").value === "D1" && !aperta(),
    el("f_id").value === "D1" ? "la finestra si è riaperta sopra la scheda aperta" : "scheda D1 non aperta");

  document.title = `RISULTATO ${esiti.join(" ")}`;
}, 500));
