// Soci (index.html), dalla 3.19: il pulsante della scheda si chiama «Scarica» e il PDF porta in fondo al nome il
// numero di tessera, per ritrovarlo fra i file scaricati.
// - Con la tessera 80: scheda-MO-DAVIDE-80.pdf.
// - Senza numero di tessera il nome resta quello di prima: scheda-MO-DAVIDE.pdf.
// - Accenti, apostrofi e spazi diventano trattini come nel nome: D'ANGELO NICOLÒ, tessera 7 → scheda-D-ANGELO-NICOLO-7.pdf.
// jsPDF è finto: ogni comando di disegno non fa niente, save() annota il nome del file.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const saved = [];
  const doc = new Proxy({}, { get: (target, name) => {
    if (name === "save") return (file) => { saved.push(file); };
    if (name === "splitTextToSize") return (t) => [String(t)];
    if (name === "getTextWidth") return () => 10;
    if (name === "internal") return { pageSize: { getWidth: () => 210, getHeight: () => 297 } };
    if (name === "then") return undefined;
    return () => doc;
  } });
  window.jspdf = { jsPDF: function () { return doc; } };
  FAKE.risposta = () => [];
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const fill = (id, value) => { el(id).value = value; el(id).dispatchEvent(new Event("input", { bubbles: true })); };
  const download = async (last, first, card) => {
    fill("f_cognome", last); fill("f_nome", first); fill("f_numero_tessera", card);
    saved.length = 0;
    el("btnScarica").click();
    await wait(600);
    return saved.join(",");
  };

  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      const label = el("btnScarica")?.textContent.replace(/\s+/g, " ").trim();
      test("pulsante", label === "Scarica", `testo «${label}»`);
      let file = await download("MO", "DAVIDE", "80");
      test("conTessera", file === "scheda-MO-DAVIDE-80.pdf", `file «${file}»`);
      file = await download("MO", "DAVIDE", "");
      test("senzaTessera", file === "scheda-MO-DAVIDE.pdf", `file «${file}»`);
      file = await download("D'ANGELO", "NICOLÒ", " 7 ");
      test("accenti", file === "scheda-D-ANGELO-NICOLO-7.pdf", `file «${file}»`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 1500));
}
