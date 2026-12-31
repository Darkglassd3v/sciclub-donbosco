// «Profilo personale» (dalla 3.47.0): chi è collegato scrive nome, cognome e sci club, che firmano i messaggi ai soci (il
// sollecito dei Pagamenti, pagamenti-solleciti.js).
// - Si apre con la matita accanto al nome (dalla 3.47.1); la finestra mostra quello che c'è già.
// - La barra mostra nome e cognome, o l'email finché mancano; salvato il profilo, cambia subito e resta per la pagina dopo.
// - Si salva con set_my_profile(), solo per sé. Se non riesce la finestra resta aperta, con i dati e il motivo.
// In un blocco: gli script della pagina e della prova hanno gli stessi nomi globali.
{
  const calls = [];
  let failing = true, saved = 0;
  FAKE.risposta = (t, r) => {
    calls.push([t, r.filtri, r.parametri]);
    if (t === "profiles") return [{ first_name: "Paola", last_name: "Neri", club: { id: 7, name: "SCI CLUB MONCALVO" } }];
    if (t === "affiliated_clubs") return [{ id: 7, name: "SCI CLUB MONCALVO" }, { id: 9, name: "SCI CLUB PROVA" }];
    return [];
  };
  FAKE.errore = (t) => (t === "rpc:set_my_profile" && failing ? { message: "rete assente" } : null);
  window.addEventListener("profilo", () => saved++);
  const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
  window.addEventListener("load", () => setTimeout(async () => {
    const r = [];
    const test = (nome, passed, why) => r.push(`${nome}=${passed ? "ok" : `NO(${why})`}`);
    try {
      const box = innerWidth > 1000 ? ".barra-azioni" : ".menu-fondo";
      if (innerWidth <= 1000) document.querySelector(".apri-menu").click();
      await wait(100);
      const user = document.querySelector(`${box} .barra-utente`), button = document.querySelector(`${box} .voce-profilo`);
      const shown = () => [...document.querySelectorAll(".barra-utente")].map((x) => x.querySelector(".chi").textContent).join("|");
      test("senzaNome", shown() === "prova@sciclub.it|prova@sciclub.it", shown());
      const [u, b] = [user, button || user].map((x) => x.getBoundingClientRect());
      test("matita", button?.querySelector("svg") && b.width >= 44 && b.height >= 44 && button.getAttribute("aria-label") === "Modifica il profilo personale",
        `${b.width}x${b.height} «${button?.getAttribute("aria-label")}»`);
      test("accanto", b.left >= u.right - 1 && b.left - u.right <= 12 && Math.abs((b.top + b.bottom) / 2 - (u.top + u.bottom) / 2) <= 6 && b.right <= innerWidth,
        `nome ${Math.round(u.left)}-${Math.round(u.right)} alto ${Math.round(u.top)}, matita ${Math.round(b.left)} alta ${Math.round(b.top)}`);
      button.focus();
      button.click();
      await wait(300);
      const dialog = el("dlgProfilo");
      test("finestra", dialog?.open && dialog.matches("dialog.finestra"), "non si apre");
      test("suaRiga", calls.some(([t, f]) => t === "profiles" && f.some((x) => x[0] === "eq" && x[1] === "user_id" && x[2] === "prova")), "letto senza user_id");
      test("compilata", el("profiloNome").value === "Paola" && el("profiloCognome").value === "Neri" && el("profiloClub").value === "7",
        `${el("profiloNome").value} ${el("profiloCognome").value} ${el("profiloClub").value}`);
      const clubs = [...el("profiloClub").options].map((o) => o.text).join("|");
      test("club", clubs === "Sci Club Don Bosco Asti|SCI CLUB MONCALVO|SCI CLUB PROVA", clubs);
      test("etichette", ["profiloNome", "profiloCognome", "profiloClub"].every((id) => dialog.querySelector(`label[for="${id}"]`)), "manca un'etichetta");
      test("largo", dialog.getBoundingClientRect().right <= innerWidth && document.documentElement.scrollWidth <= innerWidth + 1, `${dialog.getBoundingClientRect().right}`);
      const save = async () => { dialog.querySelector('[type="submit"]').click(); await wait(200); };
      const sent = () => calls.filter(([t]) => t === "rpc:set_my_profile").map((c) => c[2]);
      el("profiloNome").value = "";
      await save();
      test("obbligatorio", !sent().length && dialog.open, "salvato senza nome");
      el("profiloNome").value = " Luca ";
      el("profiloCognome").value = "D'Angelo";
      el("profiloClub").value = "";
      await save();
      const warning = dialog.querySelector('[role="alert"]');
      test("errore", dialog.open && /rete assente/.test(warning?.textContent) && !saved && el("profiloNome").value.trim() === "Luca", `«${warning?.textContent}»`);
      FAKE.errore = null;
      FAKE.risposta = ((before) => (t, q) => (t === "rpc:set_my_profile" ? (calls.push([t, q.filtri, q.parametri]), null) : before(t, q)))(FAKE.risposta);
      await save();
      test("salvato", JSON.stringify(sent().at(-1)) === JSON.stringify({ first_name: "Luca", last_name: "D'Angelo", club_id: null }), JSON.stringify(sent().at(-1)));
      test("chiusa", !document.querySelector("#dlgProfilo[open]") && saved === 1
        && document.activeElement === (innerWidth > 1000 ? button : document.querySelector(".apri-menu")),
        `aperta ${dialog.open}, eventi ${saved}, fuoco ${document.activeElement?.tagName}`);
      test("nomeInBarra", shown() === "Luca D'Angelo|Luca D'Angelo", shown());
      test("paginaDopo", localStorage.getItem("sciclub-ruolo").includes("Luca D'Angelo"), localStorage.getItem("sciclub-ruolo").slice(-80));
    } catch (e) { r.push(`eccezione=NO(${String(e?.message || e).slice(0, 120)})`); }
    document.title = "RISULTATO " + r.join(" ");
  }, 900));
}
