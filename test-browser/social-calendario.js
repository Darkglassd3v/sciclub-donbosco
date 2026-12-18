// Calendari generati dalla pagina Social: mese nelle date e avviso leggibile senza coprire il contenuto.
const giteCalendario = [
  ["03", "Pila"], ["05", "Sestriere"], ["09", "Monginevro", true], ["10", "Serre Chevalier"],
  ["12", "Monterosa Ski"], ["16", "Sestriere"], ["17", "Sestriere", true], ["19", "Serre Chevalier"],
  ["23", "Monginevro", true], ["24", "Sestriere", true], ["26", "Monginevro"], ["30", "Monginevro", true], ["31", "Monginevro"],
].map(([giorno, title, course], i) => ({ id: `G${i}`, kind: "gita", title, course: !!course, event_date: `2027-01-${giorno}`, status: "bozza" }));
FAKE.risposta = (tabella, richiesta) => {
  if (tabella === "trip_days") return [{ weekday: 0, color: "#FCCF02" }, { weekday: 2, color: "#B3261E" }, { weekday: 6, color: "#084C8D" }];
  return tabella === "social_events" && richiesta.colonne !== "photo" ? giteCalendario : [];
};
window.addEventListener("load", () => setTimeout(async () => { try {
  await document.fonts.ready;
  const risultati = [];
  const prova = (nome, ok) => risultati.push(`${nome}=${ok ? "ok" : "NO"}`);
  location.hash = "calendario";
  showSection();
  el("calMese").value = "2027-01";
  drawMonthCalendar();
  await new Promise(resolve => setTimeout(resolve, 200));
  const sovrapposti = (a, b) => a.right > b.left && a.left < b.right && a.bottom > b.top && a.top < b.bottom;
  const controlla = (cv, nome) => {
    const avviso = cv.querySelector(".avviso-meteo");
    prova(`${nome}-avviso`, !!avviso);
    if (!avviso) return;
    const area = avviso.getBoundingClientRect(), tela = cv.getBoundingClientRect();
    const ostacoli = [...cv.querySelectorAll(".giorno, .meta, .corso, .tit, .isc, .tessera")];
    const rettangoli = ostacoli.flatMap(n => {
      if (!n.classList.contains("meta")) return [n.getBoundingClientRect()];
      const intervallo = document.createRange(); intervallo.selectNodeContents(n);
      return [...intervallo.getClientRects()];
    });
    prova(`${nome}-libero`, !rettangoli.some(r => sovrapposti(area, r)));
    prova(`${nome}-interno`, area.left >= tela.left && area.right <= tela.right && area.top >= tela.top && area.bottom <= tela.bottom);
    prova(`${nome}-colori`, getComputedStyle(avviso).backgroundColor === "rgb(179, 38, 30)" && getComputedStyle(avviso).color === "rgb(255, 255, 255)");
    prova(`${nome}-date`, cv.querySelector(".giorno").textContent === "Dom 3/01");
    prova(`${nome}-nessunTaglio`, !avviso.hasAttribute("data-copre") && [...cv.querySelectorAll(".giorno, .meta")].every(n => n.scrollWidth <= n.clientWidth + 1));
  };
  const tele = [...el("anteprimaCalendario").querySelectorAll(".cv")];
  prova("dueFormati", tele.length === 2);
  tele.forEach((cv, i) => controlla(cv, `pagina-${i}`));
  prova("trediciGite", tele.every(cv => cv.querySelectorAll(".giorno").length === 13));
  prova("nessunAvvisoOverflow", [...el("anteprimaCalendario").querySelectorAll(".sborda")].every(n => n.hidden));
  // Pochi viaggi e località lunghe: il riquadro cerca spazio senza modificare il testo.
  const box = document.createElement("div"); document.body.append(box);
  for (const story of [false, true]) for (const destinazione of ["Pila", "Serre Chevalier con tuffo alle Terme"]) {
    box.innerHTML = drawCalendar("Calendario di gennaio", [["g0", "03/01", destinazione, true]], "2027-01", story);
    const eccesso = fit(box);
    controlla(box.querySelector(".cv"), `singola-${story}-${destinazione.length}`);
    prova(`singola-fit-${story}-${destinazione.length}`, !eccesso);
  }
  box.remove();
  document.title = "RISULTATO " + risultati.join(" ");
} catch (errore) { document.title = `RISULTATO eccezione=NO(${errore.message})`; } }, 900));
