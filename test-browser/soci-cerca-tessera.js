// Soci (index.html), dalla 3.20: la ricerca trova anche il numero di tessera, come l'Elenco soci dalla 3.19.
// - Un termine di sole cifre chiede al database il numero di tessera esatto, senza contare gli zeri davanti, e non
//   un pezzo di cognome, nome o codice fiscale («40» non pesca le cifre dei codici fiscali).
// - Basta una cifra: «7» cerca la tessera 7 (le parole cercano da due lettere in su, come prima).
// - Insieme al nome: «rossi 40» chiede il nome e la tessera.
// - Etichetta e segnaposto dicono che si cerca anche per numero tessera.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const asked = [];
  FAKE.risposta = (t, r) => { if (t === "members" && r.filtri.some((f) => f[0] === "or" || f[1] === "card_number")) asked.push(r.filtri); return []; };
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const cardFilter = (filters) => filters.find((f) => f[1] === "card_number");
  const nameFilter = (filters) => filters.find((f) => f[0] === "or");
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      asked.length = 0;
      await searchDatabase("40", 8);
      test("tessera", asked.length === 1 && cardFilter(asked[0])?.[0] === "eq" && cardFilter(asked[0])?.[2] === "40" && !nameFilter(asked[0]),
        JSON.stringify(asked));
      asked.length = 0;
      await searchDatabase("040", 8);
      test("zeri", asked.length === 1 && cardFilter(asked[0])?.[2] === "40", JSON.stringify(asked));
      asked.length = 0;
      await searchDatabase("rossi 40", 8);
      test("conNome", asked.length === 1 && cardFilter(asked[0])?.[2] === "40" && /last_name\.ilike\.%rossi%/.test(nameFilter(asked[0])?.[1] || "")
        && !/40/.test(nameFilter(asked[0])?.[1] || ""), JSON.stringify(asked));
      asked.length = 0;
      el("searchInput").value = "7";
      el("searchInput").dispatchEvent(new Event("input", { bubbles: true }));
      await wait(300);
      test("unaCifra", asked.length === 1 && cardFilter(asked[0])?.[2] === "7", JSON.stringify(asked));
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
