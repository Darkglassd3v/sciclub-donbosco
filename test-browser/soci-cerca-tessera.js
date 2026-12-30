// Soci (index.html), dalla 3.20: la ricerca trova anche il numero di tessera, come l'Elenco soci dalla 3.19.
// - Un termine di sole cifre arriva com'è a search_members(), che cerca il numero di tessera esatto senza contare gli
//   zeri davanti e non un pezzo di codice fiscale (supabase/test_ruoli.sh).
// - Basta una cifra: «7» cerca la tessera 7 (le parole cercano da due lettere in su, come prima).
// - Insieme al nome: «rossi 40» chiede il nome e la tessera.
// - Etichetta e segnaposto dicono che si cerca anche per numero tessera.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const asked = [];
  FAKE.risposta = (t, r) => { if (t === "rpc:search_members") asked.push(r.parametri.terms.join(" ")); return []; };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      asked.length = 0;
      await searchDatabase("40", 8);
      await searchDatabase("040", 8);
      await searchDatabase("rossi 40", 8);
      test("tessera", asked.join("|") === "40|040|rossi 40", JSON.stringify(asked));
      asked.length = 0;
      el("searchInput").value = "7";
      el("searchInput").dispatchEvent(new Event("input", { bubbles: true }));
      await wait(300);
      test("unaCifra", asked.join("|") === "7", JSON.stringify(asked));
      asked.length = 0;
      el("searchInput").value = "r";
      el("searchInput").dispatchEvent(new Event("input", { bubbles: true }));
      await wait(300);
      test("unaLettera", asked.length === 0, JSON.stringify(asked));
      const label = document.querySelector('label[for="searchInput"]')?.textContent || "";
      test("etichetta", /numero tessera/i.test(label) && /numero tessera/i.test(el("searchInput").placeholder), `«${label}» «${el("searchInput").placeholder}»`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 800));
}
