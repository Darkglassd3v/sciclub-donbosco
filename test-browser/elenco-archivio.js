// Elenco soci (elenco.html), soci delle stagioni passate (richiesta dell'11/12/2026): un volontario ha cercato in
// Elenco soci una persona che Registra soci diceva «già presente» e non l'ha trovata, perché l'elenco mostra solo gli
// iscritti della stagione. Ora:
// - sotto il titolo la pagina dice che mostra solo gli iscritti della stagione;
// - se la ricerca (almeno 3 caratteri) non trova iscritti, la tabella lo dice e la pagina cerca fra i soci non iscritti quest'anno
//   (enrolled_at vuoto) con una sola lettura e li mostra, al massimo 5, con cognome, nome e nascita;
// - «Apri la scheda» porta a index.html?socio=<id> solo a chi ha il permesso «soci» (qui a 1280 px); a 500 px la
//   prova gira con un ruolo senza «soci»: i nomi si vedono, il pulsante no;
// - con meno di 3 caratteri, o se la ricerca trova iscritti, nessuna lettura in più;
// - un numero di telefono si cerca anche fra i soci delle stagioni passate.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  localStorage.removeItem("sciclub-elenco-colonne");
  const conSoci = window.innerWidth >= 800;
  if (!conSoci) {
    FAKE.rpc.my_access = [{ email: "prova@sciclub.it", role: "segreteria", real_role: "segreteria", change_password: false,
      permissions: ["elenco", "riepilogo"] }];
  }
  const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, "0")}`;
  const SOCI = [
    { id: id(1), card_number: "3", last_name: "ROSSI", first_name: "MARIO", card_type: "ORDINARIA", payer_id: null, phone: "3330000001" },
    { id: id(2), card_number: "7", last_name: "BIANCHI", first_name: "ANNA", card_type: "ORDINARIA", payer_id: null, phone: null,
      club: { name: "MONCALVO" } },
  ];
  const PASSATI = [
    { id: id(21), last_name: "VERDI", first_name: "PIA", birth_date: "1980-02-03" },
    { id: id(22), last_name: "VERDI", first_name: "PAOLO", birth_date: null },
  ];
  const archivio = [];
  FAKE.rpc.current_season = "2026-09-01T00:00:00+00:00";
  FAKE.risposta = (t, r) => {
    if (t === "affiliated_clubs") return [{ name: "MONCALVO" }];
    if (t === "season_members") return SOCI;
    if (t !== "members") return [];
    if (r.filtri.some((f) => f[0] === "is" && f[1] === "enrolled_at" && f[2] === null)) {
      archivio.push(r);
      return PASSATI;
    }
    return [];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const box = () => document.getElementById("archivioSoci");
  const visibile = () => Boolean(box() && !box().hidden && box().textContent.trim());
  const testo = () => (box()?.textContent || "").replace(/\s+/g, " ").trim();
  const search = async (text) => {
    const campo = el("cercaSoci");
    campo.value = text;
    campo.dispatchEvent(new Event("input", { bubbles: true }));
    await wait(800);
  };

  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const test = (nome, ok, perche) => r.push(`${nome}=${ok ? "ok" : `NO(${perche})`}`);
    await wait(400);

    const sotto = document.body.textContent.replace(/\s+/g, " ");
    test("sottotitolo", sotto.includes("Mostra solo i soci iscritti nella stagione 2026/27."), "manca la riga sotto il titolo");

    await search("ve");
    test("dueCaratteri", archivio.length === 0 && !visibile(), `letture ${archivio.length}`);

    await search("rossi");
    test("trovatoIscritto", archivio.length === 0 && !visibile(), `letture ${archivio.length}`);

    await search("verdi");
    const lettura = archivio[archivio.length - 1];
    test("unaLettura", archivio.length === 1, `letture ${archivio.length}`);
    test("cercaVerdi", JSON.stringify(lettura?.filtri || []).includes("VERDI"), JSON.stringify(lettura?.filtri || []).slice(0, 100));
    test("massimo5", (lettura?.filtri || []).some((f) => f[0] === "limit" && f[1] <= 6), "manca il limite");
    const vuota = (document.querySelector("#elencoSoci td.vuota")?.textContent || "").trim();
    test("nessunIscritto", vuota === "Nessun iscritto 2026/27 con questa ricerca.", vuota || "nessuna riga vuota");
    test("passati", testo().includes("Fra i soci delle stagioni passate, non iscritti quest'anno:")
      && testo().includes("VERDI PIA") && testo().includes("nascita 03/02/1980") && testo().includes("VERDI PAOLO"), testo().slice(0, 160));
    const link = [...(box()?.querySelectorAll("a") || [])].map((a) => `${a.getAttribute("href")}:${a.textContent.trim()}`);
    test("pulsante", conSoci
      ? link.join("|") === `index.html?socio=${id(21)}:Apri la scheda|index.html?socio=${id(22)}:Apri la scheda`
      : link.length === 0, link.join("|") || "nessun pulsante");
    const nomeLink = box()?.querySelector("a")?.getAttribute("aria-label");
    test("nomeNelPulsante", !conSoci || nomeLink === "Apri la scheda: VERDI PIA", nomeLink || "senza aria-label");

    await search("333 123 4567");
    const telefono = archivio[archivio.length - 1];
    test("telefono", archivio.length === 2 && JSON.stringify(telefono?.filtri || []).includes("3331234567"),
      `letture ${archivio.length}, ${JSON.stringify(telefono?.filtri || []).slice(0, 100)}`);

    await search("");
    test("svuotata", !visibile(), "il riquadro è rimasto");

    // Filtro sci club: BIANCHI è iscritta con un altro club. Niente soci passati, e la riga dice del filtro.
    const prima = archivio.length;
    el("filtroClub").value = "DON BOSCO";
    el("filtroClub").dispatchEvent(new Event("change"));
    await search("bianchi");
    const riga = (document.querySelector("#elencoSoci td.vuota")?.textContent || "").trim();
    test("altroClub", archivio.length === prima && !visibile()
      && riga === "Nessun iscritto 2026/27 dello sci club scelto con questa ricerca.", `letture ${archivio.length - prima}, «${riga}»`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 500));
}
