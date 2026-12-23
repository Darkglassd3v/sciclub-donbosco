// Soci (index.html), «A carico di un familiare» (dalla 3.38, richiesta del 23/12/2026): si può scegliere solo chi
// è iscritto nella stagione in corso e ha un'agevolazione famiglia con ancora un posto libero. Prima la ricerca
// prendeva tutto l'archivio, e un familiare poteva finire sotto un socio dell'anno scorso.
// - I posti: le persone dell'agevolazione meno il capofamiglia e i familiari a carico senza tessera loro. Il socio
//   aperto non si conta: chi è già in un nucleo pieno deve poter ritrovare il suo capofamiglia.
//   Lo ritrova sempre anche chi ci sta con la tessera sua (openedMember.payer_id).
// - Un'agevolazione messa nel listino a pagina aperta si rilegge, non passa per piena.
// - La ricerca in alto resta su tutto l'archivio.
// - Senza risultati la pagina dice cosa fare; se una lettura non riesce no: non si sa.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const TRE = "3 PERSONE CON ASSICURAZIONE";
  const capo = (id, first_name) => ({ id, last_name: "BIANCO", first_name, card_number: "12", family_discount: TRE });
  const VECCHIO = { id: "V", last_name: "BIANCO", first_name: "VECCHIO", card_number: null };
  const CAPI = [capo("L", "LIBERO"), capo("P", "PIENO"), capo("T", "TESSERATO")];
  const FAMILIARI = [
    { id: "l1", payer_id: "L", card_type: null },
    { id: "p1", payer_id: "P", card_type: null }, { id: "p2", payer_id: "P", card_type: null },
    // Ha la sua tessera: non occupa un posto dell'agevolazione.
    { id: "t1", payer_id: "T", card_type: null }, { id: "t2", payer_id: "T", card_type: "TESSERA ORDINARIA" },
  ];
  const has = (r, ...filter) => r.filtri.some((f) => JSON.stringify(f) === JSON.stringify(filter));
  const search = (r) => r.filtri.some((f) => f[0] === "or");
  let capi = CAPI, broken = null, listino = [TRE];
  FAKE.risposta = (t, r) => {
    if (t === "prices") return listino.map((name) => ({ category: "FAMIGLIA", name, price: 110, min_role: "utente", insurance: null, people: 3 }));
    if (t !== "members") return [];
    if (search(r)) {
      return has(r, "not", "enrolled_at", "is", null) && has(r, "not", "family_discount", "is", null) ? capi : [...CAPI, VECCHIO];
    }
    const ids = r.filtri.find((f) => f[0] === "in" && f[1] === "payer_id")?.[2];
    return ids ? FAMILIARI.filter((f) => ids.includes(f.payer_id)) : [];
  };
  FAKE.errore = (t, r) => (t === "members" && broken && broken(r) ? { message: "rete assente" } : null);
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const box = () => el("payerResults");
  const visible = () => box().style.display !== "none";
  const text = () => box().textContent.replace(/\s+/g, " ").trim();
  const cerca = async (testo) => { el("f_payerDisplay").value = testo; await searchPayer(); await wait(100); };

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      await wait(300);
      el("searchInput").value = "bianco";
      await searchMembers(); await wait(200);
      test("archivioIntero", /VECCHIO/.test(el("searchResults").textContent), el("searchResults").textContent.slice(0, 80));

      el("pagaFamiliare").click();
      await cerca("bianco");
      test("soloIscritti", visible() && !/VECCHIO/.test(text()), text());
      test("postoLibero", /LIBERO/.test(text()) && /TESSERATO/.test(text()), text());
      test("nucleoPieno", !/PIENO/.test(text()), text());

      el("f_id").value = "p2";
      await cerca("bianco");
      test("suoCapofamiglia", /PIENO/.test(text()), text());
      el("f_id").value = "p3";
      openedMember = { id: "p3", payer_id: "P", card_type: "TESSERA ORDINARIA" };
      await cerca("bianco");
      test("suoCapofamigliaConTessera", /PIENO/.test(text()), text());
      el("f_id").value = "";
      openedMember = null;

      listino = [TRE, "3 PERSONE NUOVA"];
      capi = [{ ...capo("N", "NUOVA"), family_discount: "3 PERSONE NUOVA" }];
      await cerca("bianco");
      test("listinoRiletto", /NUOVA/.test(text()), text());

      capi = [capo("P", "PIENO")];
      await cerca("bianco");
      test("avviso", visible() && /posti liberi/.test(text()) && !box().querySelector(".result-item"), `visibile ${visible()} «${text()}»`);
      await cerca("b");
      test("avvisoSparisce", !visible(), "avviso rimasto con una lettera sola");

      capi = CAPI;
      broken = search;
      await cerca("bianco");
      test("erroreRicerca", !visible(), text());
      broken = (q) => q.filtri.some((f) => f[0] === "in");
      await cerca("bianco");
      test("erroreNuclei", !visible(), text());
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
