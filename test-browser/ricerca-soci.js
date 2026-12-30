// Soci (index.html), ricerca: le parole vanno a search_members() (dalla 3.43) ripulite. «%» e «_» nel database fanno da
// jolly: una parola che resta vuota («*») non filtra niente e si salta. L'indirizzo è lo stesso per ogni ricerca: con
// uno nuovo a ogni lettera il browser chiede prima il permesso (OPTIONS), e i nomi cercati finiscono nei registri.
// PostgREST filtra e ordina una funzione solo per le colonne lette: una che manca è un errore 42703, che qui non si vede.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const asked = [];
  FAKE.risposta = (t, r) => { if (t === "rpc:search_members" || r.filtri.some((f) => f[0] === "or")) asked.push(r); return []; };
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const terms = () => JSON.stringify(asked.map((x) => x.parametri?.terms));
    try {
      await searchDatabase('ro*ss"i%_\\', 8);
      test("senzaJolly", terms() === '[["rossi"]]', terms());
      asked.length = 0;
      await searchDatabase("* d'angelo", 8);
      test("vuotoSaltato", terms() === `[["d'angelo"]]`, terms());
      asked.length = 0;
      await searchDatabase("rossi", 8);
      await searchDatabase("rossi ma", 8);
      const address = asked.map((x) => JSON.stringify([x.tabella, x.colonne, x.filtri]));
      test("stessoIndirizzo", asked.length === 2 && address[0] === address[1] && !/rossi/i.test(address[0]), address.join(" / "));
      asked.length = 0;
      await searchDatabase("rossi", 50, "id-aperto", true);
      const read = asked[0].colonne.split(",");
      const used = asked[0].filtri.filter((f) => f[0] !== "limit").map((f) => f[1]);
      test("colonneDeiFiltri", used.includes("enrolled_at") && used.every((c) => read.includes(c)), `filtri ${used} su ${read}`);
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 500));
}
