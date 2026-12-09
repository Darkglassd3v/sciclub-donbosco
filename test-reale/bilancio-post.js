// PAGINA: bilancio.html
// RUOLO: admin
// Bilancio, movimenti raggruppati per post collegato sulla copia vera (dalla 3.31.0): l'elenco ha una riga per post e
// una per ogni movimento senza post (bilancio-post.sql); la riga del post con più movimenti dice quanti sono, le
// fatture allegate e il netto; il totale è lo stesso con e senza raggruppamento.
{
  const text = (node) => node?.textContent.replace(/\s+/g, " ").trim() || "";
  const euro = (n) => Math.abs(Number(n)).toLocaleString("it-IT", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const visible = () => [...document.querySelectorAll("#elencoMovimenti tr")].filter((tr) => tr.getClientRects().length);
  window.addEventListener("load", () => setTimeout(() => { try {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    const box = document.getElementById("raggruppaPost");
    const rows = visible();
    const total = text(rows.at(-1));
    test("righe", rows.length - 1 === Number(EXPECTED.righe), `${rows.length - 1} righe, attese ${EXPECTED.righe} (movimenti ${EXPECTED.tutti})`);
    const group = rows.map(text).find((x) => x.includes(`${EXPECTED.movimenti} movimenti`)) || "";
    test("gruppo", group.includes(euro(EXPECTED.netto)) && new RegExp(`${EXPECTED.fatture} su ${EXPECTED.movimenti}`).test(group),
      `attesi ${EXPECTED.movimenti} movimenti, ${EXPECTED.fatture} fatture, netto ${euro(EXPECTED.netto)}`);
    if (box) { box.checked = false; box.dispatchEvent(new Event("change", { bubbles: true })); }
    const flat = visible();
    test("senzaGruppi", flat.length - 1 === Number(EXPECTED.tutti) && text(flat.at(-1)) === total, `${flat.length - 1} righe`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 120)})`; } }, 4000));
}
