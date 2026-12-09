// PAGINA: ricerca/index.html
// RUOLO: superadmin
// Cerca socio, ricerca per numero di telefono (richiesta del 9/12/2026: una chiamata da un numero sconosciuto, forse di
// un socio). Il numero si scrive com'è, col +39 e gli spazi, e deve uscire il socio che ha quel numero, solo lui; un
// pezzo di 7 cifre lo trova ancora. Sulla copia vera: i telefoni sono salvati come li hanno scritti i volontari.
{
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const items = () => [...document.querySelectorAll("#risultati > li")].map((li) => li.textContent.replace(/\s+/g, " ").trim());
  const search = async (text) => {
    const q = document.getElementById("q");
    q.value = text;
    q.dispatchEvent(new Event("input", { bubbles: true }));
    await wait(2500);
    return items();
  };
  window.addEventListener("load", () => setTimeout(async () => { try {
    const r = [];
    const t = EXPECTED.telefono;
    let found = await search(`+39 ${t.slice(0, 3)} ${t.slice(3, 6)} ${t.slice(6)}`);
    r.push(`numeroIntero=${found.length === 1 && found[0].includes(EXPECTED.cognome) ? "ok"
      : `NO(${found.length} risultati${found.length ? ", " + found[0].slice(0, 40) : ""})`}`);
    found = await search(t.slice(3));
    r.push(`pezzo=${found.some((x) => x.includes(EXPECTED.cognome)) ? "ok" : `NO(${found.length} risultati senza il socio)`}`);
    const hint = document.getElementById("q").placeholder + " " + (document.getElementById("suggerimento")?.textContent || "");
    r.push(`suggerimento=${/telefono/i.test(hint) ? "ok" : `NO(${hint.trim().slice(0, 100)})`}`);
    document.title = "RISULTATO " + r.join(" ");
  } catch (e) { document.title = `RISULTATO eccezione=NO(${String(e?.message || e).slice(0, 150)})`; } }, 2500));
}
