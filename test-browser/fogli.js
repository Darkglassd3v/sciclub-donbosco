// Fogli pullman (fogli.html), dalla 3.39: il superadmin sceglie colonne, ordine e gruppi dei fogli delle Stampe.
// - Due riquadri, corsisti e abbonamenti: prima le colonne scelte nel loro ordine, poi le altre. Cognome e Nome sono
//   sempre presenti; «Gite fatte» e «Raggruppa per corso» solo dove servono.
// - «Su» e «Giù» cambiano l'ordine, con un annuncio; «Salva» scrive solo quel foglio.
// - Un salvataggio che non riesce, anche senza righe cambiate, lo dice e lascia le scelte.
// - A 500 px niente esce dallo schermo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const saved = [];
  let fail = false, none = false;
  FAKE.errore = (t, r) => (fail && t === "print_sheets" && r.filtri.some(([f]) => f === "update") ? { message: "rete assente" } : null);
  FAKE.risposta = (t, r) => {
    if (t !== "print_sheets") return [];
    const update = r.filtri.find(([f]) => f === "update");
    if (update) { if (!fail && !none) saved.push([update[1], r.filtri.find(([f]) => f === "eq")]); return none ? [] : [{ sheet: "x" }]; }
    return [
      { sheet: "abbonamenti", fields: ["tessera", "cognome", "nome", "gite"], sort_by: "tessera", by_course: false },
      { sheet: "corsisti", fields: ["cognome", "nome", "corso"], sort_by: "cognome", by_course: true }];
  };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      const box = (kind) => document.querySelector(`[data-foglio="${kind}"]`);
      const keys = (kind) => [...box(kind).querySelectorAll("li input")].map((i) => `${i.value}${i.checked ? "+" : ""}`);
      const courses = box("corsisti"), passes = box("abbonamenti");
      test("colonne", keys("corsisti").slice(0, 4).join(",") === "cognome+,nome+,corso+,tessera" && keys("abbonamenti").slice(0, 4).join(",") === "tessera+,cognome+,nome+,gite+",
        `${keys("corsisti")} / ${keys("abbonamenti")}`);
      test("soloDoveServe", !courses.querySelector('input[value="gite"]') && courses.querySelector("[data-gruppi]")?.checked && !passes.querySelector("[data-gruppi]")
        && passes.querySelector("select").value === "tessera", "gite o gruppi nel foglio sbagliato");
      test("nomiFissi", ["cognome", "nome"].every((k) => courses.querySelector(`input[value="${k}"]`).disabled), "Cognome o Nome si possono togliere");
      const button = (key, dir) => courses.querySelector(`[data-colonna="${key}"][data-sposta="${dir}"]`);
      button("corso", "su").click();
      test("sposta", keys("corsisti").slice(0, 3).join(",") === "cognome+,corso+,nome+" && /Corso ora è la colonna 2/.test(text(courses.querySelector("[aria-live]")))
        && document.activeElement === button("corso", "su") && button("cognome", "su").disabled, `${keys("corsisti")} «${text(courses.querySelector("[aria-live]"))}»`);
      courses.querySelector('input[value="telefono"]').click();
      courses.querySelector("[data-gruppi]").click();
      courses.querySelector("select").value = "eta";
      const save = courses.querySelector("[data-salva]");
      fail = true; save.click(); await wait(200);
      test("nonSalvato", !saved.length && /rete assente/i.test(text(document.body)) && !save.disabled && !courses.querySelector("[data-gruppi]").checked, "errore non mostrato o scelte perse");
      fail = false; none = true; save.click(); await wait(200);
      test("nessunaRiga", /nessuna riga cambiata/i.test(text(document.body)), "nessuna riga cambiata e nessun avviso");
      none = false; save.click(); await wait(200);
      test("salvato", JSON.stringify(saved) === JSON.stringify([[{ fields: ["cognome", "corso", "nome", "telefono"], sort_by: "eta", by_course: false }, ["eq", "sheet", "corsisti"]]]),
        JSON.stringify(saved));
      passes.querySelector("[data-salva]").click(); await wait(200);
      test("altroFoglio", saved[1]?.[1][2] === "abbonamenti" && saved[1][0].by_course === false, JSON.stringify(saved[1]));
      test("dentroLoSchermo", document.documentElement.scrollWidth <= innerWidth, `largo ${document.documentElement.scrollWidth}`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 700));
}
