// PAGINA: bilancio.html
// RUOLO: admin
// Bilancio, «Mostra la persona» sulla copia vera (dalla 3.31.0): per chi ha più spese anticipate nella stagione, i
// totali in fondo all'elenco sono quelli calcolati dal database (bilancio-persona.sql) e c'è una riga «Rimborso
// ricevuto» per ogni rimborso della stagione. I nomi restano nel browser: l'esito dice solo ok o le cifre.
{
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const euro = (n) => Math.abs(Number(n)).toLocaleString("it-IT", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  window.addEventListener("load", () => setTimeout(() => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const filter = document.getElementById("filtroPersona");
    if (!filter) { document.title = "RISULTATO filtro=NO(manca «Mostra la persona»)"; return; }
    filter.value = EXPECTED.persona;
    filter.dispatchEvent(new Event("change", { bubbles: true }));
    const rows = [...document.querySelectorAll("#elencoMovimenti tr")].filter((tr) => tr.getClientRects().length).map(text);
    const all = rows.join(" / ");
    test("scelta", filter.value === EXPECTED.persona, "persona non fra le scelte");
    test("spese", new RegExp(`Spese anticipate[^0-9]*${euro(EXPECTED.spese).replace(".", "\\.")}`).test(all), `attese ${euro(EXPECTED.spese)}`);
    test("ricevuto", new RegExp(`Ricevuto dal club[^0-9]*${euro(EXPECTED.ricevuto).replace(".", "\\.")}`).test(all), `attesi ${euro(EXPECTED.ricevuto)}`);
    const d = Number(EXPECTED.differenza);
    test("differenza", d > 0 ? new RegExp(`Ancora da avere[^0-9]*${euro(d).replace(".", "\\.")}`).test(all)
      : d < 0 ? new RegExp(`Credito[^0-9]*${euro(d).replace(".", "\\.")}`).test(all) : /In pari/.test(all), `differenza ${d}`);
    const refunds = rows.filter((x) => /Rimborso ricevuto/i.test(x)).length;
    test("righeRimborso", refunds === Number(EXPECTED.rimborsi), `${refunds} righe, attese ${EXPECTED.rimborsi}`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 4000));
}
