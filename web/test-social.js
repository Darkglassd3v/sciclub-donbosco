// Controllo dei pezzi dei post social che possono sbagliare in silenzio
// (web/social-templates.js): colore del giorno, prezzo facoltativo, testo del
// post, indirizzo con UTM, contrasto dei colori di uno sponsor, cosa manca a
// un post per essere pronto.
//
//   node web/test-social.js

const assert = require("assert");
const { fit, dataLunga: longDate, dataCorta: shortDate, categoriaGita: tripCategory, categoria: categoryName, impostaColoriGita: setTripColors, impostaContatti: setContacts, contattiDi: contactsOf, modelloPost: postTemplate,
        contrasto: contrast, schiarisci: lighten, indirizzoUtm: utmAddress, testoPost: postText, mancanti: missingItems, nomePost, SOCIAL,
        disegnaPost: drawPost, disegnaCalendario: drawCalendar, misurePost: postSizes, evidenzia: highlight, coloreNuovo: newColor, giornoMese: dayOfMonth, posFoto: photoPos, zoomFoto: zoomPhoto,
        formatiCampagna: campaignFormats, disegnaCopertina: drawCover, photo, parametriInserzione: adUrlParams, LIMITI_META: META_LIMITS,
        INVITI_META: META_CTAS, marchio: brand, logoSuChiaro: logoOnLight, logoSuScuro: logoOnDark, disegnaCarosello: drawCarousel, impostaColoreEventi: setEventColor, impostaColoriExtra: setBadgeColors } = require("./social-templates.js");

// --- Date e colore del giorno -----------------------------------------------

assert.strictEqual(longDate("2027-01-12"), "Martedì 12 gennaio");
assert.strictEqual(shortDate("2027-01-09"), "09/01");
// Colori di partenza, prima che la pagina carichi trip_days.
assert.strictEqual(tripCategory("2027-01-12"), "g2");    // martedì: rosso
assert.strictEqual(tripCategory("2027-01-16"), "g6");    // sabato: blu
assert.strictEqual(tripCategory("2027-01-17"), "g0");    // domenica: giallo
assert.strictEqual(tripCategory("2027-01-15"), "gita");  // venerdì: blu del club
assert.strictEqual(tripCategory(null), "gita");
assert.strictEqual(categoryName("g2").c, "#B3261E");
assert.strictEqual(categoryName("g2").day, "Mar");
assert.strictEqual(categoryName("g2").ink, "#FFFFFF");          // bianco sul rosso
assert.strictEqual(categoryName("g0").ink, "#06396A");       // blu scuro sul giallo
assert.strictEqual(categoryName("g2").txt, "#B3261E");       // il rosso si legge già su bianco
assert.ok(contrast(categoryName("g0").txt, "#FFFFFF") >= 4.5, "il giallo dei prezzi non si legge su bianco");
assert.strictEqual(categoryName("evento").c, "#147A45");     // gli eventi: il loro colore, di partenza il verde

// Giorni cambiati dalla pagina: sabato giallo, domenica blu, venerdì verde, niente martedì.
setTripColors({ 6: "#FCCF02", 0: "#084C8D", 5: "#147A45" });
assert.strictEqual(tripCategory("2027-01-12"), "gita", "il martedì tolto colora ancora");
assert.strictEqual(tripCategory("2027-01-15"), "g5");
assert.strictEqual(categoryName(tripCategory("2027-01-16")).c, "#FCCF02");
assert.strictEqual(categoryName(tripCategory("2027-01-17")).c, "#084C8D");
assert.strictEqual(postTemplate({ kind: "gita", event_date: "2027-01-15", title: "X" }, "post").cat, "g5");
setTripColors({ 2: "#B3261E", 6: "#084C8D", 0: "#FCCF02" });

// --- Prezzo facoltativo -----------------------------------------------------

const trip = {
  kind: "gita", event_date: "2027-01-12", title: "La Thuile",
  prices: [[null, "€ 52"]], show_price: true,
  stops: [["6:30", "Asti"], ["6:45", "Moncalvo"]], deadline: "2027-01-10", course: false,
};
assert.deepStrictEqual(postTemplate(trip, "post").prices, [[null, "€ 52"]]);
// La scadenza come la vuole chi pubblica: "giovedì 8/12", uguale nell'immagine e nel testo.
assert.strictEqual(postTemplate(trip, "post").deadline, "entro domenica 10/1");
assert.match(postText(trip), /Quota soci: € 52/);

// Ritrovo (dalla 3.15.5): l'ora in cui presentarsi alla partenza sotto la data. Nella tessera «ore …» con l'ora del
// ritrovo al posto di quella della partenza, il resto del post identico; nel testo «Ritrovo alle …, partenza alle … da …».
const meeting = { ...trip, card_stop: "Asti", meeting_time: "6:15" };
for (const fmt of ["post", "story"]) {
  const html = drawPost(postTemplate(meeting, fmt));
  assert.ok(html.includes(">ore 6:15<") && !html.includes(">ore 6:30<") && !html.includes("ritrovo"), `${fmt}: nella tessera non c'è l'ora del ritrovo`);
  // Nei riquadri delle partenze il ritrovo non si ripete: andava a capo e stringeva il luogo (26/11/2026).
  const fermate = (html.match(/<div class="fermata">.*?<\/div>/g) || []).join("");
  assert.ok(fermate.includes("<b>6:30</b>") && !fermate.includes("ritrovo"), `${fmt}: il ritrovo ripetuto nelle partenze`);
}
// La fascia dell'ora nella tessera (26/11/2026): gialla con la scritta blu per ogni giorno, come le ore delle
// partenze; sul riquadro giallo della domenica invece blu con la scritta gialla, se no non si vedrebbe.
const band = (date) => (drawPost(postTemplate({ ...meeting, event_date: date }, "post")).match(/--em:([^;]+);--em-ink:([^;"]+)/) || []).slice(1).join(" ");
assert.strictEqual(band("2027-01-12"), "#FCCF02 #084C8D", "martedì: la fascia non è gialla con la scritta blu");
assert.strictEqual(band("2027-01-16"), "#FCCF02 #084C8D", "sabato: la fascia non è gialla con la scritta blu");
assert.strictEqual(band("2027-01-17"), "#084C8D #FCCF02", "domenica: la fascia non è blu con la scritta gialla");
assert.match(postText(meeting), /Ritrovo alle 6:15, partenza alle 6:30 da Asti\nAltre partenze: ore 6:45 Moncalvo/);
assert.doesNotMatch(postText(meeting), /Partenze: /, "le partenze ripetute dopo il ritrovo");
// Senza fermata scelta il ritrovo vale per la prima; con una fermata sola niente «Altre partenze».
assert.match(postText({ ...trip, stops: [["6:30", "Asti"]], meeting_time: "6:15" }), /Ritrovo alle 6:15, partenza alle 6:30 da Asti\n/);
assert.doesNotMatch(postText({ ...trip, stops: [["6:30", "Asti"]], meeting_time: "6:15" }), /Altre partenze/);
// Senza ritrovo scritto (dalla 3.15.6): il ritrovo è sempre 15 minuti prima della partenza sotto la data, anche
// nei post già fatti; il campo «Ritrovo» serve solo quando è diverso.
assert.ok(drawPost(postTemplate(trip, "post")).includes(">ore 6:15<"), "senza ritrovo scritto la tessera non dice 15 minuti prima");
assert.match(postText(trip), /Ritrovo alle 6:15, partenza alle 6:30 da Asti\nAltre partenze: ore 6:45 Moncalvo/);
const autoBand = (t) => (drawPost(postTemplate({ ...trip, stops: [[t, "Asti"]] }, "post")).match(/<em data-fit[^>]*>([^<]*)<\/em>/) || [])[1];
assert.strictEqual(autoBand("06:45"), "ore 06:30", "lo zero davanti all'ora va tenuto");
assert.strictEqual(autoBand("7:05"), "ore 6:50", "a cavallo dell'ora");
assert.strictEqual(autoBand("07.00"), "ore 06.45", "col punto");
assert.strictEqual(autoBand("ore 7:00"), "ore 6:45", "con «ore» davanti");
assert.strictEqual(autoBand("mattina"), "ore mattina", "un orario che non si legge resta com'è, senza ritrovo");
assert.doesNotMatch(postText({ ...trip, stops: [["mattina", "Asti"]] }), /Ritrovo/);
assert.ok(drawPost(postTemplate({ ...trip, card_stop: "Moncalvo" }, "post")).includes(">ore 6:30<"), "il ritrovo non segue la partenza sotto la data");

const withoutPrice = { ...trip, show_price: false };
assert.deepStrictEqual(postTemplate(withoutPrice, "post").prices, [], "prezzo nascosto ma ancora nel disegno");
assert.doesNotMatch(postText(withoutPrice), /€/, "prezzo nascosto ma ancora nel testo del post");

// Una riga di prezzo lasciata vuota nel form non diventa una cifra vuota.
assert.deepStrictEqual(postTemplate({ ...trip, prices: [["Adulti", ""]] }, "post").prices, []);

// --- Testo del post ---------------------------------------------------------

const text = postText(trip);
assert.match(text, /^❄️ Martedì 12 gennaio: gita a La Thuile!/);
assert.match(text, /Ritrovo alle 6:15, partenza alle 6:30 da Asti\nAltre partenze: ore 6:45 Moncalvo/);
assert.match(text, /Iscrizioni entro domenica 10\/1\n/);
assert.match(text, /#lathuile/);
// Senza contatti il testo non ha la riga dei telefoni (vuota).
assert.doesNotMatch(text, /Info e iscrizioni/, "riga dei telefoni senza contatti");

// Ogni post ha i suoi contatti, scelti dalla rubrica: nome, telefono e, se
// ci sono, gli orari fra parentesi, nell'ordine del post.
setContacts([
  { id: "s", name: "Segreteria", phone: "011 123 4567", hours: "lun–ven 18–20", is_default: true },
  { id: "m", name: "Marco", phone: "333 765 4321", hours: null },
  { id: "x", name: "", phone: "347 000 0000" },  // riga a metà: non va nei post
]);
assert.strictEqual(SOCIAL.contatti.length, 2);
assert.doesNotMatch(postText(trip), /Info e iscrizioni/, "contatti della rubrica su un post che non li ha scelti");
assert.match(postText({ ...trip, contacts: ["m", "s"] }),
  /Info e iscrizioni: 📞 Marco 333 765 4321 · Segreteria 011 123 4567 \(lun–ven 18–20\)\n/);
assert.match(postText({ ...trip, contacts: ["m"] }), /Info e iscrizioni: 📞 Marco 333 765 4321\n/);
// Un contatto tolto dalla rubrica sparisce dal post, e uno a metà non c'entra.
assert.deepStrictEqual(contactsOf({ contacts: ["tolto", "x", "s"] }).map((c) => c.name), ["Segreteria"]);
assert.deepStrictEqual(postTemplate({ ...trip, contacts: ["s"] }, "post").contatti.map((c) => c.phone), ["011 123 4567"]);
// Il testo della gita come lo vuole chi pubblica (26/11/2026): emoji, righe vuote e a capo uguali a questo.
setContacts([{ id: "c", name: "Cesare", phone: "3485171707" }, { id: "b", name: "Beppe", phone: "3393291015" },
  { id: "d", name: "Domenico", phone: "3895794663" }]);
assert.strictEqual(postText({ kind: "gita", event_date: "2026-12-01", title: "Cervinia\nValtournenche", contacts: ["c", "b", "d"],
  stops: [["06:45", "Asti, Piazza d'Armi (lato via Antico Ippodromo)"]], card_stop: "Asti, Piazza d'Armi (lato via Antico Ippodromo)",
  prices: [], show_price: true }), [
  "❄️ Martedì 1 dicembre: gita a Cervinia Valtournenche!",
  "",
  "⌚ Ritrovo alle 06:30, partenza alle 06:45 da Asti",
  "📍 Piazza d'Armi (lato via Antico Ippodromo)",
  "",
  "Info e iscrizioni: 📞 Cesare 3485171707 · Beppe 3393291015 · Domenico 3895794663",
  "",
  "🔗 Canale WhatsApp «Sci Club Don Bosco Asti»: link in bio (su Facebook https://is.gd/sciclubdb_fb)",
  "🔔 Attiva la campanella per non perdere i prossimi eventi!",
  "",
  "#sciclubdonboscoasti #sci #montagna #cervinia #matterhornskiparadise",
].join("\n"));
// Un luogo senza virgola: «da …» e niente riga col segnaposto.
assert.match(postText({ kind: "gita", event_date: "2026-12-01", title: "Pila", stops: [["7:00", "Moncalvo"]] }),
  /⌚ Ritrovo alle 6:45, partenza alle 7:00 da Moncalvo\n\n/);
setContacts([]);

// --- Campagna sponsor -------------------------------------------------------

const santero = {
  name: "958 Santero", level: "Main sponsor", url: "www.santero.it/bollicine?lang=it", handle: "@santero958",
  color_dark: "#432A09", color_light: "#F7F0E2", color_accent: "#E6AC34", alcohol: true,
};
const campaign = { kind: "sponsor", title: "Una stagione\nda brindare.", subtitle: "Gite, corsi e gare sociali.", cta: "Scopri" };

const url = new URL(utmAddress(santero, campaign, "story", "2026/27"));
assert.strictEqual(url.hostname, "www.santero.it");
assert.strictEqual(url.searchParams.get("lang"), "it", "persi i parametri che l'indirizzo aveva già");
assert.strictEqual(url.searchParams.get("utm_source"), "instagram");
assert.strictEqual(url.searchParams.get("utm_medium"), "story");
assert.strictEqual(url.searchParams.get("utm_campaign"), "958santero-202627");
assert.strictEqual(url.searchParams.get("utm_content"), "unastagionedabrindare");
assert.strictEqual(utmAddress({ ...santero, url: "" }, campaign, "post", "2026/27"), "");
// Un indirizzo dello sponsor scritto male («www.santero it») non deve rompere il
// testo del post (testoPost), né l'apertura dei post della campagna: niente link.
assert.doesNotThrow(() => utmAddress({ ...santero, url: "www.santero it" }, campaign, "post", "2026/27"));
assert.strictEqual(utmAddress({ ...santero, url: "www.santero it" }, campaign, "post", "2026/27"), "");

const sponsorText = postText(campaign, santero, "2026/27");
assert.match(sponsorText, /^Una stagione da brindare\./);
assert.match(sponsorText, /@santero958/);
assert.ok(sponsorText.includes(SOCIAL.avvertenzaAlcol), "sponsor alcolico senza avvertenza");
assert.ok(!postText(campaign, { ...santero, alcohol: false }, "2026/27").includes(SOCIAL.avvertenzaAlcol),
  "avvertenza su uno sponsor non alcolico");

// --- Pronto o da completare (elenco e testata del post) ---------------------

assert.deepStrictEqual(missingItems(trip), [], "gita completa segnata da completare");
assert.deepStrictEqual(missingItems({ ...trip, deadline: null, prices: [] }), [], "quota e scadenza della gita sono facoltative");
assert.deepStrictEqual(missingItems({ kind: "gita", title: " ", stops: [["", ""]], prices: [[null, ""]] }),
  ["la meta", "il giorno", "le partenze"]);
assert.deepStrictEqual(missingItems({ kind: "evento", title: "Cena sociale" }), [], "un evento senza data non è un errore");
assert.deepStrictEqual(missingItems({ kind: "corso", title: "Corso bambini" }), [], "il corso senza data non è un errore");
assert.deepStrictEqual(missingItems({ kind: "sponsor", title: "Brindiamo" }), ["lo sponsor"]);
assert.deepStrictEqual(missingItems({ kind: "sponsor", title: "Brindiamo", sponsor_id: "s1" }), []);
// Un post può essere fatto solo di sottotesto; senza né titolo né sottotesto manca qualcosa.
assert.deepStrictEqual(missingItems({ kind: "servizi", title: "", subtitle: "Palestra aperta il martedì" }), []);
assert.deepStrictEqual(missingItems({ kind: "servizi", title: " ", subtitle: "" }), ["il titolo o il sottotesto"]);
assert.deepStrictEqual(missingItems({ kind: "gita", title: "", subtitle: "x", event_date: "2027-01-10", stops: [["7", "Asti"]],
  prices: [[null, "40 €"]], deadline: "2027-01-05" }), ["la meta"], "la gita senza meta");
assert.strictEqual(nomePost({ title: "", subtitle: "Prima riga\nseconda" }), "Prima riga");
assert.strictEqual(nomePost({ title: "Cena\nsociale", subtitle: "x" }), "Cena");

// --- Colori -----------------------------------------------------------------

assert.strictEqual(contrast("#000000", "#FFFFFF").toFixed(1), "21.0");
assert.strictEqual(contrast("#FFFFFF", "#000000").toFixed(1), "21.0");   // l'ordine non conta
assert.ok(contrast(santero.color_light, santero.color_dark) > 4.5, "crema su marrone non si legge");
assert.strictEqual(lighten("#000000", .5), "#808080");

// --- Grafica dei post: la K, post e calendario 4:5 -----------------------------

assert.deepStrictEqual(postSizes(), { w: 1080, h: 1350 }, "il post non è 4:5");

// Un solo blu e un solo giallo: eventi col loro colore, calendario blu, le gite col colore del loro giorno.
assert.deepStrictEqual(newColor("evento"), { c: "#147A45", ink: "#FFFFFF" });
assert.deepStrictEqual(newColor("cal"), { c: "#084C8D", ink: "#FFFFFF" });
assert.deepStrictEqual(newColor("g0"), { c: "#FCCF02", ink: "#084C8D" });
assert.deepStrictEqual(newColor("g2"), { c: "#B3261E", ink: "#FFFFFF" });
assert.strictEqual(newColor("gita").c, "#084C8D", "gita in un giorno senza colore");

// Orari, prezzi e date scritti a mano finiscono in evidenza, il resto no.
assert.strictEqual(highlight("ore 20:00"), "<b>ore 20:00</b>");
assert.strictEqual(highlight("soci € 30 · bambini 15 €"), "soci <b>€ 30</b> · bambini <b>15 €</b>");
assert.strictEqual(highlight("entro mercoledì 7 aprile"), "entro <b>mercoledì 7 aprile</b>");
assert.strictEqual(highlight("fino al 13 gennaio, dal 14/01"), "fino al <b>13 gennaio</b>, dal <b>14/01</b>");
assert.strictEqual(highlight("Palestra Way Assauto, Asti"), "Palestra Way Assauto, Asti");
assert.strictEqual(highlight("<i>12.50 €</i>"), "&lt;i&gt;<b>12.50 €</b>&lt;/i&gt;", "il testo non è passato da escS");
// Evidenziato a mano (pulsante Evidenzia): fra asterischi, che spariscono; nel sottotesto niente automatico.
assert.strictEqual(highlight("Tutti i mercoledì *fino al 13 gennaio*"), "Tutti i mercoledì <b>fino al 13 gennaio</b>");
assert.strictEqual(highlight("dal 21 ottobre *fino al 13 gennaio*", false), "dal 21 ottobre <b>fino al 13 gennaio</b>");
assert.strictEqual(highlight("*<i>*"), "<b>&lt;i&gt;</b>", "il pezzo evidenziato non passa da escS");
assert.strictEqual(highlight("2 * 3 = 6"), "2 * 3 = 6", "un asterisco solo non è un'evidenza");
{
  const ev = { kind: "corso", title: "Presciistica", event_date: "2026-10-21", subtitle: "Ogni mercoledì\n*fino al 13 gennaio*",
    facts: [["Per chi", "*soci* tesserati"]] };
  assert.ok(!postText(ev).includes("*"), "asterischi nel testo da incollare");
  assert.match(postText(ev), /Ogni mercoledì\nfino al 13 gennaio/);
  // (il CSS ha i suoi asterischi, nei calc(): si cercano i segni attaccati alle parole)
  const signs = /\*(fino|soci)|(gennaio|soci)\*/;
  const html = drawPost(postTemplate(ev, "post"));
  assert.ok(html.includes("<b>fino al 13 gennaio</b>") && !signs.test(html), "evidenza del sottotesto");
}
assert.strictEqual(dayOfMonth("2027-01-14"), "giovedì 14 gennaio");
assert.strictEqual(dayOfMonth(null), "");
{
  setContacts([{ id: 1, name: "Marco", phone: "333 1" }]);
  const ev = { kind: "gita", title: "La Thuile", event_date: "2027-01-17", stops: [["ore 6:30", "Asti"]], prices: [[null, "€ 52"]],
    deadline: "2027-01-14", course: true, hook: " Tutti in pista! ", contacts: [1] };
  const m = postTemplate(ev, "post");
  assert.strictEqual(m.scadenza, "giovedì 14 gennaio");
  assert.strictEqual(m.hook, "Tutti in pista!");
  assert.strictEqual(m.iso, "2027-01-17");
  // Il corso nello stesso giorno: la coccarda verde, appesa alla tessera.
  for (const fmt of ["post", "story"]) {
    assert.ok(drawPost(postTemplate(ev, fmt)).includes('class="stella"'), `${fmt}: manca la coccarda del corso`);
    assert.ok(!drawPost(postTemplate({ ...ev, course: false }, fmt)).includes('class="stella"'), `${fmt}: coccarda senza corso`);
  }
  // K: il titolo è solo la meta (fino a due righe), la data nella tessera con la prima partenza, il testo che si adatta.
  for (const fmt of ["post", "story"]) {
    const html = drawPost(postTemplate(ev, fmt));
    assert.ok(!html.includes("<small>Gita a</small>") && html.includes(`<div class="tit meta" data-cede><div data-righe="2" data-due="${fmt === "story" ? 124 : 104}" style="--t:${fmt === "story" ? 168 : 150}px">La Thuile`), `k ${fmt}: titolo della gita`);
    assert.ok(html.includes('class="gancio">Tutti in pista!<'), `k ${fmt}: il gancio scritto`);
    assert.ok(drawPost(postTemplate({ ...ev, hook: "" }, fmt)).includes('class="gancio">Gita a<'), `k ${fmt}: senza gancio dice «Gita a»`);
    // Le partenze in riquadri, una per fermata, con l'ora; il titolo cede la riga vuota se serve.
    assert.strictEqual((html.match(/class="fermata"/g) || []).length, ev.stops.length, `k ${fmt}: un riquadro per partenza`);
    assert.ok(html.includes("<b>6:30</b>") && !html.includes("Partenze: "), `k ${fmt}: partenze ancora in riga`);
    assert.ok(html.includes('class="tit meta" data-cede'), `k ${fmt}: il titolo non cede lo spazio`);
    assert.ok(html.includes("data-adatta") && html.includes(">domenica<") && html.includes(">ore 6:15<") && !html.includes("ore ore"), `k ${fmt}: tessera o adattamento`);
    assert.ok(html.includes("sciclubdonboscoasti@gmail.com") && html.includes("333 1") && html.includes("giovedì 14 gennaio"), `k ${fmt}: iscrizioni, telefono o scadenza`);
    assert.ok(html.includes(`height:${fmt === "story" ? 1920 : 1350}px`) && html.includes(" senza-foto"), `k ${fmt}: misura o fondo senza foto`);
    assert.strictEqual(html.includes(" story"), fmt === "story");
  }
  // Il luogo dell'evento: una riga sua col segnaposto, una volta sola.
  const kEv = drawPost(postTemplate({ kind: "corso", title: "Presciistica", event_date: "2026-10-21", place: "Palestra Way Assauto, Asti" }, "story"));
  assert.ok(kEv.includes('<p class="dove"><svg') && (kEv.match(/Palestra Way Assauto/g) || []).length === 1, "k: il luogo dell'evento");
  const kPhoto = drawPost(postTemplate({ ...ev, photo: "https://x/foto.jpg" }, "post"));
  assert.ok(kPhoto.includes('class="foto" src="https://x/foto.jpg"') && kPhoto.includes("piano finestra") && !kPhoto.includes("senza-foto"), "k: la foto");
  assert.ok(!drawPost(postTemplate({ ...ev, hook: "", title: "Gita sociale a Pila" }, "post")).includes('class="gancio">Gita a<'), "k: «Gita a Gita»");
  // Un titolo con caratteri HTML resta testo.
  assert.ok(!drawPost(postTemplate({ ...ev, title: "<img src=x>" }, "post")).includes("<img src=x>"), "titolo non passato da escS");

  // Evento: l'Orario va nella tessera, il luogo nella riga col segnaposto, le Iscrizioni in fondo.
  const dinner = { kind: "cena", title: "Cena di fine stagione", event_date: "2027-04-10", prices: [["soci", "€ 30"]],
    facts: [["Orario", "ore 20:00"], ["Dove", "Salone dell'oratorio"], ["Iscrizioni", "entro mercoledì 7 aprile"]] };
  const k = drawPost(postTemplate(dinner, "post"));
  assert.ok(k.includes('<em data-fit style="font-size:58px">ore 20:00</em>') && (k.match(/20:00/g) || []).length === 1, "l'orario ripetuto fuori dalla tessera");
  assert.ok(k.includes("<span>Salone dell'oratorio</span></p>") && k.includes("<p>Iscrizioni entro <b>mercoledì 7 aprile</b></p>"));
  // Senza data: niente tessera, e l'informazione resta fra i dati.
  const courseItem = postTemplate({ kind: "corso", title: "Corso bambini", facts: [["Età", "5–12 anni"]] }, "post");
  assert.ok(!drawPost(courseItem).includes('class="tessera"') && drawPost(courseItem).includes("<p>Età: 5–12 anni</p>"));
  // Un post di solo sottotesto prende il nome del tipo come titolo.
  assert.ok(drawPost(postTemplate({ kind: "evento", title: "", subtitle: "Negozio aperto" }, "post")).includes(">Evento</div>"));

  // Calendario del mese: la tessera col mese e quante gite, il giorno corto, il corso.
  const rows = [["g0", "10/01", "Prato Nevoso", true], ["g6", "16/01", "Sestriere", false]];
  const cal = drawCalendar("Calendario di gennaio", rows, "2027-01");
  assert.ok(cal.includes('font-size:54px">gennaio</span><b>2</b>') && cal.includes(">Dom 10/01<") && cal.includes('class="corso">corso<')
    && cal.includes("height:1350px"));
  // Il calendario anche in story.
  assert.ok(drawCalendar("Gennaio", rows, "2027-01", true).includes("height:1920px"), "manca la story del calendario");
  // La tessera della gita prende il colore del giorno: il sabato blu con le scritte bianche, la domenica resta gialla.
  const card = (iso) => drawPost(postTemplate({ ...trip, event_date: iso }, "post")).match(/<div class="tessera"[^>]*>/)[0];
  assert.ok(card("2027-01-16").includes("background:#084C8D;color:#FFFFFF;--em:#FCCF02"), "tessera del sabato");
  // Un evento tiene i colori di prima: la fascia gialla vale solo per le gite.
  assert.ok(!drawPost(postTemplate({ kind: "evento", title: "Cena", event_date: "2027-01-17", event_time: "20:00" }, "post")).includes("--em:#FCCF02;--em-ink:#084C8D"),
    "la fascia gialla anche sugli eventi");
  assert.ok(card("2027-01-19").includes("background:#B3261E"), "tessera del martedì");
  // La domenica resta gialla; la fascia dell'ora blu con la scritta gialla (26/11/2026).
  assert.strictEqual(card("2027-01-17"), '<div class="tessera" style="background:#FCCF02;color:#084C8D;--em:#084C8D;--em-ink:#FCCF02">', "tessera della domenica");
  // Ora, luogo e scadenza di un evento hanno un campo loro e diventano le informazioni che le grafiche conoscono.
  const preski = { kind: "corso", title: "Ginnastica presciistica", event_date: "2026-10-21", event_time: "ore 19:30",
    place: "Palestra Way Assauto, Asti", deadline: "2026-10-19",
    facts: [["Orario", "19:00"], ["Dove", "vecchio"], ["Quando", "ogni mercoledì"], ["Iscrizioni", "in negozio"]] };
  assert.deepStrictEqual(postTemplate(preski, "post").facts, [["Orario", "ore 19:30"], ["Dove", "Palestra Way Assauto, Asti"],
    ["Quando", "ogni mercoledì"], ["Iscrizioni", "entro lunedì 19 ottobre"]], "campi nuovi o doppioni delle informazioni scritte a mano");
  assert.deepStrictEqual(postTemplate({ ...preski, event_time: "", place: null, deadline: null }, "post").facts, preski.facts,
    "senza i campi nuovi le informazioni scritte a mano devono restare tutte");
  assert.deepStrictEqual(postTemplate({ ...preski, event_time: "dalle 18 alle 20" }, "post").facts[0], ["Orario", "dalle 18 alle 20"]);
  assert.match(postText(preski), /Orario: ore 19:30\nDove: Palestra Way Assauto, Asti\nQuando: ogni mercoledì\nIscrizioni: entro lunedì 19 ottobre/);
  assert.ok(drawPost(postTemplate(preski, "post")).includes('<em data-fit style="font-size:58px">ore 19:30</em>'), "l'ora nella tessera");
  // I telefoni stanno in una riga sola (un elemento), e la frase dice che si può anche telefonare.
  setContacts([{ id: 3, name: "Cesare", phone: "3485171707" }, { id: 4, name: "Irene", phone: "3330000089" }]);
  const html = drawPost(postTemplate({ ...preski, contacts: [3, 4] }, "post"));
  assert.strictEqual((html.match(/class="tel"/g) || []).length, 1, "un telefono per riga");
  assert.ok(html.includes("Iscrizioni in negozio, via mail o al telefono") && html.includes("<b>3330000089</b>"));
  assert.ok(drawPost(postTemplate(preski, "post")).includes("Iscrizioni in negozio o via mail"));
  setContacts([]);
}

// L'ordine dei campi del form in social.html: salvare un post con un ordine
// mancante dava "Cannot read properties of undefined (reading 'gita')".
{
  const page = require("fs").readFileSync(require("path").join(__dirname, "social.html"), "utf8");
  const read = (nome) => (0, eval)(`(${page.match(new RegExp(`const ${nome} = (\\{[^\\n]*\\}|\\{[\\s\\S]*?\\n  \\});`))[1]})`);
  const order = read("FIELD_ORDER");
  for (const g of ["gita", "evento"]) assert.ok(Array.isArray(order[g]), `manca ORDINE_CAMPI.${g}`);
  // Ogni nome dell'ordine è un campo del form: sortFields() lo cerca per
  // data-campo, e uno che non c'è finirebbe nel form come la scritta "null".
  const fields = new Set([...page.matchAll(/data-campo="([A-Za-z]+)"/g)].map((m) => m[1]));
  const sponsor = (0, eval)(page.match(/const SPONSOR_ORDER = (\[[^\]]*\]);/)[1]);
  for (const [dove, list] of [...Object.entries(order), ["ORDINE_SPONSOR", sponsor]]) {
    for (const nome of list) assert.ok(fields.has(nome), `${dove}: "${nome}" non è un data-campo di social.html`);
  }
  // Un titolo solo per tutte le grafiche: il campo «Titolo della story» non c'è più (28/10).
  assert.ok(!/id="fTitoloStory"/.test(page) && !sponsor.includes("titoloStory"), "il campo «Titolo della story» c'è ancora");
}

// --- Classi che la pagina (Bulma) ha già: nel post prenderebbero colori e margini di Bulma ---
{
  const ev = { kind: "gita", title: "La Thuile", event_date: "2026-10-03", stops: [["06:40", "Asti"], ["06:20", "Nizza Monferrato"]],
    deadline: "2026-10-23", course: true, contacts: [] };
  for (const fmt of ["post", "story"]) {
    const classes = [...drawPost(postTemplate(ev, fmt)).matchAll(/class="([^"]+)"/g)].flatMap((m) => m[1].split(/\s+/));
    for (const c of ["box", "tag", "title", "button", "card", "content", "notification", "column", "columns", "media", "level"])
      assert.ok(!classes.includes(c), `${fmt}: la classe "${c}" è anche di Bulma`);
  }
}


// --- Foto spostata (photo_x, photo_y) ---------------------------------------

assert.strictEqual(photoPos({}), "50% 45%", "senza posizione la foto deve restare dov'era");
assert.strictEqual(photoPos({ photo_x: null, photo_y: "" }), "50% 45%");
assert.strictEqual(photoPos({ photo_x: 0, photo_y: 100 }), "0% 100%", "lo zero è una posizione, non «vuoto»");
assert.strictEqual(photoPos({ photo_x: 150, photo_y: -3 }), "100% 0%");
assert.strictEqual(photoPos({ photo_x: "20;color:red", photo_y: 12.6 }), "50% 13%", "nello style solo numeri");
assert.strictEqual(zoomPhoto({}), 1);
assert.strictEqual(zoomPhoto({ photo_zoom: 130 }), 1.3);
assert.strictEqual(zoomPhoto({ photo_zoom: 50 }), 1, "la foto non deve mai essere più piccola del riquadro");
assert.strictEqual(zoomPhoto({ photo_zoom: 999 }), 3);
{
  const html = drawPost(postTemplate({ kind: "gita", title: "Pila", event_date: "2027-01-17", photo: "data:image/jpeg;base64,AA", photo_x: 10, photo_y: 80 }, "post"));
  assert.ok(html.includes("--pos:10% 80%"), "la posizione non arriva al post");
  assert.ok(html.includes("--zoom:1"), "senza ingrandimento la foto deve restare 1");
  const trip = { kind: "gita", title: "Pila", event_date: "2027-01-17", stops: [["7:00", "Asti"], ["6:45", "Montegrosso"]] };
  const withNote = drawPost(postTemplate({ ...trip, subtitle: "Prova *gratuita* <b>maestri</b>" }, "post"));
  assert.ok(withNote.includes('<p class="nota">Prova gratuita &lt;b&gt;maestri&lt;/b&gt;</p>'), "la nota gialla della gita manca o non è escapata");
  assert.ok(!drawPost(postTemplate(trip, "post")).includes('class="nota"'), "senza nota niente riga gialla");
  assert.ok(postText({ ...trip, subtitle: "Prova gratuita" }, null, "2026/27").includes("Prova gratuita"), "la nota manca nel testo del post");
  const ugly = drawPost(postTemplate({ ...trip, photo: "data:image/gif;base64,AA\f);outline:77px solid red;--k:" }, "post"));
  const stile = (ugly.match(/--immagine:url\(&quot;(.*?)&quot;\)/) || [])[1] || "";
  // Dentro url("…") la stringa CSS si chiude solo con " \ e gli a capo (\n \r \f): nessuno deve restare.
  assert.ok(stile.includes("%0C") && !/["\\\n\r\f]|&quot;/.test(stile), "la foto esce dall'url() del CSS");
  // Sotto la data il ritrovo della partenza scelta, 15 minuti prima (dalla 3.15.6).
  assert.ok(drawPost(postTemplate(trip, "post")).includes("ore 6:45<"), "senza scelta va sotto la data la prima partenza");
  assert.ok(drawPost(postTemplate({ ...trip, card_stop: "Montegrosso" }, "post")).includes("ore 6:30<"), "la partenza scelta non va sotto la data");
  assert.ok(drawPost(postTemplate({ ...trip, card_stop: "Altrove" }, "post")).includes("ore 6:45<"), "un luogo tolto deve tornare alla prima");
  assert.ok(drawPost(postTemplate({ kind: "gita", title: "Pila", event_date: "2027-01-17", photo: "data:image/jpeg;base64,AA", photo_zoom: 150 }, "post")).includes("--zoom:1.5"));
  assert.ok(!drawPost(postTemplate({ kind: "gita", title: "Pila", event_date: "2027-01-17", photo_x: 10 }, "post")).includes("--pos"), "senza foto niente posizione");
}


// --- Formati della campagna sponsor e copertina -------------------------------
// Nome, livello, logo e testi li scrive a mano chi gestisce gli sponsor: nei disegni
// devono restare testo, mai HTML (le anteprime vanno in pagina con innerHTML).

{
  const bad = { ...santero, name: '<img src=x onerror=alert(1)>', level: 'Main "x"', logo: '" onerror="alert(1)', logo_dark: null };
  const c = { kind: "sponsor", title: "Riga 1\n<b>Riga 2</b>", subtitle: "<script>x</script>", cta: "<i>Vai</i>", story_title: null };
  const f = campaignFormats(c, bad, "2026/27");
  assert.deepStrictEqual(Object.keys(f), ["collab", "story", "grazie", "cover"]);
  assert.deepStrictEqual(Object.values(f).map(({ w, h }) => `${w}×${h}`), ["1080×1350", "1080×1920", "1080×1080", "820×312"]);
  for (const [k, { html, nome, breve: short }] of Object.entries(f)) {
    assert.ok(nome && short, `${k}: manca il nome del formato`);
    assert.ok(html.includes(`width:${f[k].w}px;height:${f[k].h}px`), `${k}: la tela non ha la sua misura`);
    assert.ok(!/<script|<img src=x|onerror="|<b>|<i>/.test(html), `${k}: un testo dello sponsor è diventato HTML`);
    assert.ok(html.includes(SOCIAL.avvertenzaAlcol), `${k}: sponsor alcolico senza avvertenza`);
  }
  // Gli stessi testi in tutte le grafiche (richiesta del 28/10): il titolo con l'ultima riga (o
  // l'unica) gialla, il testo del post e, dove si tocca (story) e in copertina, il pulsante; niente titolo
  // della story né frasi fisse («Grazie a chi ci sostiene», «… è sponsor dello Sci Club», «Iscrizioni aperte»).
  // La copertina Facebook resta coi colori dello sponsor (31/12/2026).
  const titleColor = (k) => (k === "cover" ? santero.color_accent : "#FCCF02");
  const withButton = ["fotoStory", "story", "cover"];
  const all = campaignFormats({ ...c, photo: "data:image/jpeg;base64,AAAA" }, santero, "2026/27");
  for (const [k, { html }] of [...Object.entries(f), ...Object.entries(all)]) {
    assert.ok(html.includes(`Riga 1<br><span style="color:${titleColor(k)}">&lt;b&gt;Riga 2&lt;/b&gt;</span>`), `${k}: manca il titolo con l'ultima riga colorata`);
    assert.ok(html.includes("&lt;script&gt;x&lt;/script&gt;"), `${k}: manca il testo del post`);
    assert.strictEqual(html.includes("&lt;i&gt;Vai&lt;/i&gt;"), withButton.includes(k), `${k}: pulsante`);
    assert.ok(!/Grazie a chi|Iscrizioni aperte|dello Sci Club Don Bosco/.test(html), `${k}: c'è ancora una frase fissa`);
  }
  const oneRow = campaignFormats({ ...c, title: "Solo titolo", story_title: "Vecchio", photo: "data:image/jpeg;base64,AAAA" }, santero, "2026/27");
  for (const [k, { html }] of Object.entries(oneRow)) {
    assert.ok(html.includes(`<span style="color:${titleColor(k)}">Solo titolo</span>`), `${k}: titolo su una riga senza colore`);
    assert.ok(!html.includes("Vecchio"), `${k}: usa ancora il titolo della story`);
  }
  assert.ok(f.story.html.includes("Main &quot;x&quot;"), "il livello dello sponsor non è nella story");
  // Il logo su una scheda bianca; se c'è solo quello per fondi scuri, su una scheda nel colore scuro; senza logo, il nome.
  assert.ok(f.story.html.includes('src="&quot; onerror=&quot;alert(1)"'));
  const withDark = campaignFormats(c, { ...santero, logo: "a.png", logo_dark: "b.png" }, "2026/27");
  assert.ok(withDark.story.html.includes('src="a.png"') && withDark.collab.html.includes('src="a.png"') && withDark.cover.html.includes('src="b.png"'));
  const onlyDark = campaignFormats(c, { ...santero, logo: null, logo_dark: "b.png" }, "2026/27");
  for (const k of ["collab", "story", "grazie"])
    assert.match(onlyDark[k].html, new RegExp(`background:${santero.color_dark}[^>]*><img src="b\\.png"`), `${k}: il logo per fondi scuri non è su una scheda scura`);
  const withoutLogo = campaignFormats({ ...c, cta: "" }, { ...santero, logo: null, alcohol: false }, "2026/27");
  assert.ok(withoutLogo.cover.html.includes("958 Santero"), "senza logo deve comparire il nome");
  // In «Grazie» il nome (senza logo) sta sulla scheda bianca: scritto nel colore scuro, non in quello chiaro.
  assert.match(withoutLogo.grazie.html, new RegExp(`background:#fff;color:${santero.color_dark}[^>]*><span[^>]*>958 Santero`), "nome dello sponsor invisibile sulla scheda bianca");
  // Titolo lungo (29/10, «Si parte per la neve / con Gimax Rent»): si restringe fino a due righe, e il testo gli scorre sotto.
  for (const k of ["collab", "story", "grazie"]) assert.match(withDark[k].html, /data-righe="2" style="--t:\d+px;font-size:var\(--t\)/, `${k}: titolo che non si restringe`);
  // Copertina: un logo largo (GIMAX, 4:1) alto 90 px entrava nel titolo; ora ha una larghezza massima.
  assert.match(withDark.cover.html, /src="b\.png" style="height:70px;max-width:150px;object-fit:contain/, "logo della copertina senza larghezza massima");
  for (const { html } of Object.values(withoutLogo)) assert.ok(!html.includes(SOCIAL.avvertenzaAlcol), "avvertenza su uno sponsor non alcolico");
}
{
  const cop = drawCover("<b>Stagione</b>", "Gite & corsi");
  assert.ok(cop.includes("width:820px;height:312px"));
  assert.ok(cop.includes("&lt;b&gt;Stagione&lt;/b&gt;") && cop.includes("Gite &amp; corsi"), "titolo della copertina non escapato");
  assert.ok(cop.includes("<svg"), "senza foto la copertina deve avere il paesaggio disegnato");
  assert.ok(photo(10, 20, 'x" onerror="y').includes('src="x&quot; onerror=&quot;y"'), "la foto esce dall'attributo src");
}


// --- Meta della gita su due righe ---------------------------------------------
// Una meta lunga va a capo invece di rimpicciolirsi; gli a capo scritti contano, al massimo due righe.
// Fuori dal titolo del post (calendario, testo, nome nell'elenco) l'a capo diventa uno spazio.

{
  const trip = { kind: "gita", event_date: "2027-01-17", stops: [["7:00", "Asti"]] };
  const titleText = (title, fmt = "post") => (drawPost(postTemplate({ ...trip, title }, fmt)).match(/<div class="tit meta"[^>]*>([\s\S]*?)<\/div><\/div>/) || [])[1] || "";
  assert.ok(titleText("Cervinia\nValtournenche").includes('data-righe="2"'), "la meta deve poter andare su due righe");
  assert.ok(titleText("Cervinia\nValtournenche").includes("Cervinia<br>Valtournenche"), "l'a capo scritto nella meta si perde");
  assert.ok(titleText("Cervinia\nValtournenche").includes("--t:104px") && titleText("Cervinia\nValtournenche", "story").includes("--t:124px"),
    "su due righe la meta deve scendere a 104 (124 nella story)");
  assert.ok(titleText("La Thuile").includes("--t:150px") && titleText("La Thuile", "story").includes("--t:168px"), "su una riga la meta resta grande");
  assert.ok(titleText("Cervinia\r\n\n  Valtournenche \n\nZermatt").includes("Cervinia<br>Valtournenche Zermatt"), "più di due righe: le altre vanno sulla seconda");
  assert.ok(titleText("La Thuile").endsWith(">La Thuile"), "una meta corta resta su una riga");
  assert.ok(!titleText("La Thuile").includes("<br>"));
  assert.ok(titleText("<b>X</b>\nY").includes("&lt;b&gt;X&lt;/b&gt;<br>Y"), "la meta deve restare testo");
  assert.ok(postText({ ...trip, title: "Cervinia\nValtournenche" }, null, "2026/27").includes("gita a Cervinia Valtournenche!"), "a capo nel testo del post");
  assert.strictEqual(nomePost({ ...trip, title: "Cervinia\nValtournenche" }), "Cervinia Valtournenche");
  const cal = drawCalendar("Calendario", [["g0", "17/01", "Cervinia\nValtournenche", false]], "2027-01");
  assert.ok(cal.includes("Cervinia Valtournenche") && !/Cervinia\s*<br>/.test(cal), "a capo nel calendario del mese");
}

// --- Campagne con l'immagine dello sponsor e inserzioni Meta ---------------
// L'immagine data dallo sponsor (es. l'auto nuova) va nei post intera: mai
// tagliata (object-fit: contain), con firma del club e logo dello sponsor.
// I formati: feed 4:5, story 9:16 e quadrato 1:1 per le inserzioni.

{
  const photoSrc = "data:image/jpeg;base64,AAAA";
  const f = campaignFormats({ ...campaign, photo: photoSrc }, { ...santero, logo: "a.png" }, "2026/27");
  // Con l'immagine i suoi tre formati, e restano anche quelli col logo (Collab, Story, Grazie, Copertina).
  assert.deepStrictEqual(Object.keys(f), ["foto", "fotoStory", "fotoQuadrata", "collab", "story", "grazie", "cover"],
    "con l'immagine dello sponsor, i suoi tre formati più quelli col logo");
  assert.strictEqual(new Set(Object.values(f).map((x) => x.breve)).size, 7, "due formati con lo stesso nome sul pulsante");
  const photoOnes = Object.fromEntries(Object.entries(f).filter(([k]) => k.startsWith("foto")));
  assert.deepStrictEqual(Object.values(photoOnes).map(({ w, h }) => `${w}×${h}`), ["1080×1350", "1080×1920", "1080×1080"]);
  for (const [k, { html, nome, breve: short }] of Object.entries(photoOnes)) {
    assert.ok(nome && short, `${k}: manca il nome del formato`);
    assert.ok(html.includes(`width:${f[k].w}px;height:${f[k].h}px`), `${k}: la tela non ha la sua misura`);
    assert.ok(html.includes(`src="${photoSrc}"`), `${k}: manca l'immagine dello sponsor`);
    assert.ok(/class="foto-sponsor"[^>]*object-fit:contain/.test(html), `${k}: l'immagine dello sponsor deve restare intera`);
    assert.ok(/src="logo-ufficiale-(blu-)?tondo\.svg"/.test(html) && html.includes('src="a.png"'), `${k}: mancano il logo tondo del club o quello dello sponsor`);
    assert.ok(html.includes(SOCIAL.avvertenzaAlcol), `${k}: sponsor alcolico senza avvertenza`);
  }
  // Il testo del post (sottotesto) c'è nel post e nella story, come nel post Collab; resta testo.
  assert.ok(["foto", "fotoStory", "fotoQuadrata"].every((k) => f[k].html.includes("Gite, corsi e gare sociali.")),
    "il testo del post non compare nelle grafiche con l'immagine");
  assert.ok(!campaignFormats({ ...campaign, subtitle: "<b>x</b>", photo: photoSrc }, santero, "2026/27").foto.html.includes("<b>x</b>"),
    "il testo del post è diventato HTML");
  const bad = campaignFormats({ ...campaign, photo: 'x" onerror="alert(1)' }, santero, "2026/27");
  for (const { html } of Object.values(bad)) assert.ok(!html.includes('onerror="'), "l'immagine dello sponsor è diventata HTML");
  // Un titolo troppo lungo stringe e, se non basta, fa comparire l'avviso (fit(), data-righe).
  // Titolo su due righe al massimo, sotto il testo del post (28/10).
  assert.ok(f.fotoQuadrata.html.includes('Una stagione<br><span style="color:#FCCF02">da brindare.</span>'), "manca il titolo nella quadrata per le inserzioni");
  assert.ok(["foto", "fotoStory", "fotoQuadrata"].every((k) => /data-righe="2"/.test(f[k].html)),
    "i titoli delle grafiche con l'immagine non si adattano allo spazio");
  // Senza immagine restano i formati col logo.
  assert.deepStrictEqual(Object.keys(campaignFormats(campaign, santero, "2026/27")), ["collab", "story", "grazie", "cover"]);
}

// Le campagne sono pubblicità: il testo lo dichiara (#adv), quello delle gite no.
assert.match(postText(campaign, santero, "2026/27"), /#adv\b/);
// Anche nelle campagne l'hashtag del club è solo #sciclubdonboscoasti (26/11/2026).
assert.match(postText(campaign, santero, "2026/27"), /#adv #sciclubdonboscoasti #958santero\b/);
assert.ok(!postText(campaign, santero, "2026/27").includes("Canale WhatsApp"), "l'invito al canale del club nel testo di una campagna");
assert.ok(!postText({ kind: "gita", title: "Sestriere", event_date: "2027-01-17" }, null, "2026/27").includes("#adv"));

// Inserzione Meta: i parametri da incollare in Gestione inserzioni («Parametri URL»).
// {{site_source_name}} lo riempie Meta (fb, ig, ...): resta scritto così, non codificato.
assert.strictEqual(adUrlParams(santero, campaign, "2026/27"),
  "utm_source={{site_source_name}}&utm_medium=paid_social&utm_campaign=958santero-202627&utm_content=unastagionedabrindare");
assert.deepStrictEqual(META_LIMITS, { ad_text: 125, ad_headline: 40, ad_description: 30 });
assert.ok(META_CTAS.includes("Scopri di più"));

// Sponsor senza logo: il nome scritto ha i colori dello sponsor (scuro sul fondo chiaro, chiaro sul
// fondo scuro), non quello del tema della pagina: col tema scuro il nome diventava chiaro su bianco.
{
  const M = brand({ name: "Prova", color_dark: "#1B2430", color_light: "#FFFFFF", color_accent: "#FCCF02" });
  assert.ok(logoOnLight(M, 70).includes("color:#1B2430"), "nome senza logo sul fondo chiaro senza il colore scuro");
  assert.ok(logoOnDark(M, 70).includes("color:#FFFFFF"), "nome senza logo sul fondo scuro senza il colore chiaro");
}

// --- Evento rimandato (richiesta del 29/10) -----------------------------------
// Causa neve, maltempo o un motivo scritto a mano (vuoto = senza motivo); la nuova data o «da definire».
// Nel post: timbro sulla tessera con la vecchia data, gancio «Gita rimandata causa neve», prima riga
// la nuova data, niente scadenza delle iscrizioni (era della data vecchia). Testo del post: l'avviso in cima.
{
  const postponed = { ...trip, postponed_reason: "neve", postponed_to: "2027-01-17" };
  assert.deepStrictEqual(postTemplate(postponed, "post").postponed, { word: "Rimandata", reason: "causa neve", newDate: "Domenica 17 gennaio" });
  assert.strictEqual(postTemplate(trip, "post").postponed, null, "gita normale segnata come rimandata");
  const html = drawPost(postTemplate(postponed, "post"));
  // Il timbro è il primo figlio: in coda toglierebbe il margine al mese (.tessera b + span:last-child).
  assert.match(html, /<div class="tessera"[^>]*><i class="timbro">Rimandata<\/i><span/, "manca il timbro sulla tessera");
  assert.ok(html.includes(">Gita rimandata causa neve<"), "manca il gancio del rinvio");
  assert.ok(html.includes("Nuova data: <b>Domenica 17 gennaio</b>"), "manca la nuova data");
  assert.ok(!html.includes("Iscrizioni entro"), "c'è ancora la scadenza della data vecchia");
  assert.ok(!drawPost(postTemplate(trip, "post")).includes("timbro"), "timbro su una gita che si fa");
  const undecided = drawPost(postTemplate({ ...trip, postponed_reason: "maltempo", postponed_to: null }, "story"));
  assert.ok(undecided.includes("Gita rimandata causa maltempo") && undecided.includes("Nuova data <b>da definire</b>"));
  // Un evento: «Rimandato», qualunque fosse il tipo di prima; il motivo scritto a mano resta testo.
  const course = { kind: "corso", event_date: "2027-01-16", title: "Corso sci", postponed_reason: "per lo <b>sciopero</b>", postponed_to: null };
  const courseHtml = drawPost(postTemplate(course, "post"));
  assert.ok(courseHtml.includes('<i class="timbro">Rimandato</i>') && courseHtml.includes(">Rimandato per lo &lt;b&gt;sciopero&lt;/b&gt;<"), "corso rimandato");
  assert.strictEqual(postTemplate({ ...course, kind: "cena" }, "post").postponed.word, "Rimandato");
  assert.strictEqual(postTemplate({ ...course, postponed_reason: "" }, "post").postponed.reason, "", "rimandato senza motivo");
  assert.ok(drawPost(postTemplate({ ...course, postponed_reason: "" }, "post")).includes(">Rimandato<"));
  const caption = postText(postponed);
  assert.strictEqual(caption.split("\n")[0], "⚠️ Gita rimandata causa neve. Nuova data: domenica 17 gennaio.", caption.split("\n")[0]);
  assert.ok(!/Iscrizioni entro/.test(caption), "scadenza della data vecchia nel testo del post");
  // Dopo l'avviso la data vecchia non deve sembrare quella della gita (review del 29/10).
  assert.strictEqual(caption.split("\n")[2], "❄️ Gita a La Thuile (era martedì 12 gennaio)", caption.split("\n")[2]);
  assert.strictEqual(postText({ ...course, postponed_reason: "" }).split("\n")[2], "Corso sci (era sabato 16 gennaio)");
  assert.strictEqual(postText({ ...course, postponed_reason: "" }).split("\n")[0], "⚠️ Rimandato. Nuova data da definire.");
}

// --- Carosello (2/11) ---------------------------------------------------------
// Tre pagine 4:5: la copertina fissa col logo, il bollino (di solito «Novità», scritto a mano
// nel post) e la linguetta «Scorri»; il post con la stessa linguetta; il finale fisso «Seguici».
{
  const ev = { kind: "corso", title: "Ginnastica Presciistica", event_date: "2026-10-21", event_time: "19:30", place: "Palestra Way Assauto, Asti" };
  const pages = drawCarousel(postTemplate(ev, "post"));
  assert.strictEqual(pages.length, 3, "il carosello ha tre pagine");
  pages.forEach((p, i) => assert.ok(p.includes("width:1080px;height:1350px"), `pagina ${i + 1} non è 1080×1350`));
  const [cover, post, outro] = pages;
  assert.ok(cover.includes(`src="${SOCIAL.logoTondo}"`), "copertina senza logo");
  assert.match(cover, /class="bollino"><span[^>]*>Novità<\/span>/, "bollino senza «Novità» di partenza");
  assert.match(cover, /class="scorri">Scorri<svg/, "copertina senza la linguetta «Scorri»");
  // La pagina del post è il post di sempre con la linguetta: niente altro cambia.
  const tab = post.match(/<div class="scorri">.*?<\/svg><\/div>/s);
  assert.ok(tab, "post del carosello senza la linguetta «Scorri»");
  assert.strictEqual(post.replace(tab[0], ""), drawPost(postTemplate(ev, "post")), "il post del carosello è diverso dal post");
  assert.ok(!drawPost(postTemplate(ev, "post")).includes("scorri"), "la linguetta è finita anche nel post normale");
  for (const t of ["Seguici", "per non perdere i prossimi eventi", "@sciclubdonbosco_asti", "Sci Club Don Bosco Asti", "Canale WhatsApp", "link in bio"])
    assert.ok(outro.includes(t), `nel finale manca «${t}»`);
  assert.ok(outro.includes(`src="${SOCIAL.fotoFinale}"`) && !outro.includes("scorri"), "finale senza foto o con la linguetta");
  // Il bollino scritto a mano, come testo; vuoto o di soli spazi torna «Novità».
  assert.match(drawCarousel(postTemplate({ ...ev, carousel_badge: "  Nuova <gita>  " }, "post"))[0], /class="bollino"><span[^>]*>Nuova &lt;gita&gt;<\/span>/);
  assert.match(drawCarousel(postTemplate({ ...ev, carousel_badge: "   " }, "post"))[0], /class="bollino"><span[^>]*>Novità<\/span>/);
  // Il testo del post (Instagram e Facebook, anche per il carosello) invita a seguire il canale WhatsApp:
  // su Instagram il link sta nella bio, su Facebook c'è il link breve che conta i clic.
  const lines = postText(ev).split("\n");
  assert.deepStrictEqual(lines.slice(-4), ["🔗 Canale WhatsApp «Sci Club Don Bosco Asti»: link in bio (su Facebook https://is.gd/sciclubdb_fb)",
    "🔔 Attiva la campanella per non perdere i prossimi eventi!", "", "#sciclubdonboscoasti #sci #montagna #snowboard #sciclub"], lines.slice(-4).join(" | "));
  assert.ok(postText({ kind: "gita", title: "Sestriere", event_date: "2027-01-17" }).includes("🔔 Attiva la campanella"), "gita senza l'invito al canale");
  // Il bollino ha il colore del post, come la tessera: gli eventi e i weekend il loro, le gite quello del giorno.
  // Giallo e blu no: il giallo è già il suo, e il blu sparirebbe sul fondo blu della copertina (resta giallo).
  const badge = (e) => drawCarousel(postTemplate(e, "post"))[0].match(/class="bollino"><span([^>]*)>/)[1];
  const trip = (iso, title = "Sestriere") => ({ kind: "gita", title, event_date: iso });
  assert.ok(badge(ev).includes("background:#147A45;color:#FFFFFF"), `evento: ${badge(ev)}`);
  assert.ok(badge({ kind: "weekend", title: "W", event_date: "2026-12-11", end_date: "2026-12-13" }).includes("background:#147A45;color:#FFFFFF"), "weekend");
  assert.ok(badge(trip("2027-01-12")).includes("background:#B3261E;color:#FFFFFF"), "gita di martedì");
  assert.ok(!badge(trip("2027-01-17")).includes("background"), "gita di domenica: il giallo di sempre");
  assert.ok(!badge(trip("2027-01-16")).includes("background"), "gita di sabato: blu su blu");
  // Il resto della copertina e il finale non dipendono dal post.
  const pagesOf = (e) => drawCarousel(postTemplate(e, "post"));
  assert.strictEqual(pagesOf(trip("2027-01-17"))[0], pagesOf(trip("2027-01-24", "Pila"))[0], "la copertina cambia con la meta");
  assert.strictEqual(pagesOf(trip("2027-01-17"))[2], outro, "il finale cambia col post");
}

// --- Tipi di post (2/11) ---------------------------------------------------------
// Tre tipi: gita, evento (i corsi, le cene, le gare e i servizi di prima) e weekend e settimane bianche.
// Gli eventi hanno un colore loro, scelto in Impostazioni, e non quello del giorno.
{
  for (const k of ["corso", "cena", "gara", "servizi", "evento"])
    assert.strictEqual(postTemplate({ kind: k, title: "X" }, "post").cat, "evento", `${k} non è diventato un evento`);
  const ev = { kind: "evento", title: "Cena sociale", event_date: "2027-04-10" };
  const card = (e) => drawPost(postTemplate(e, "post")).match(/<div class="tessera[^"]*"[^>]*>/)[0];
  assert.strictEqual(card(ev), '<div class="tessera" style="background:#147A45;color:#FFFFFF;--em:#084C8D;--em-ink:#FFFFFF">', card(ev));
  assert.strictEqual(card({ ...ev, event_date: "2027-01-12" }), card(ev), "il martedì cambia il colore di un evento");
  setEventColor("#5b2a86");
  assert.strictEqual(categoryName("evento").c, "#5B2A86");
  assert.ok(card(ev).startsWith('<div class="tessera" style="background:#5B2A86'), card(ev));
  // Giallo come i corsi di prima: la K gialla e la tessera gialla.
  setEventColor("#FCCF02");
  assert.ok(drawPost(postTemplate(ev, "post")).includes(" giallo") && card(ev) === '<div class="tessera">', card(ev));
  setEventColor("#147A45");
  assert.strictEqual(postTemplate({ kind: "cena", title: "X", postponed_reason: "" }, "post").postponed.word, "Rimandato");

  // Weekend e settimane bianche: più giorni, senza prezzi, solo le informazioni essenziali.
  const wk = { kind: "weekend", title: "Dream Weekend al Sestriere", event_date: "2026-12-11", end_date: "2026-12-13",
    place: "Hotel Fronte Piste, Sestriere", subtitle: "Mezza pensione e skipass Vialattea", hook: "Posti limitati",
    deadline: "2026-12-01", prices: [["Adulti", "€ 250"]], show_price: true, event_time: "8:00", facts: [["Acconto", "€ 100"]] };
  const m = postTemplate(wk, "post");
  assert.strictEqual(m.cat, "evento", "il weekend non ha il colore degli eventi");
  assert.deepStrictEqual(m.prices, [], "prezzi nel post di un weekend");
  for (const fmt of ["post", "story"]) {
    const html = drawPost(postTemplate(wk, fmt));
    assert.match(html, /<div class="tessera"[^>]*><span data-fit style="font-size:\d+px">ven–dom<\/span><b class="periodo" data-fit style="font-size:\d+px">11–13<\/b>\s*<span data-fit style="font-size:\d+px">dicembre<\/span><em data-fit style="font-size:58px">2 notti<\/em><\/div>/, `${fmt}: tessera del periodo`);
    for (const t of ["Dream Weekend al Sestriere", "Posti limitati", "Hotel Fronte Piste, Sestriere", "Mezza pensione e skipass Vialattea", "Iscrizioni entro <b>martedì 1 dicembre</b>"])
      assert.ok(html.includes(t), `${fmt}: manca «${t}»`);
    for (const t of ["€ 250", "Acconto", "8:00"]) assert.ok(!html.includes(t), `${fmt}: c'è «${t}», che nel weekend non va`);
  }
  // A cavallo di due mesi, e una notte sola.
  assert.match(drawPost(postTemplate({ ...wk, event_date: "2027-01-30", end_date: "2027-02-01" }, "post")),
    />sab–lun<\/span><b class="periodo"[^>]*>30–1<\/b>\s*<span[^>]*>gen–feb<\/span><em[^>]*>2 notti</);
  assert.match(drawPost(postTemplate({ ...wk, event_date: "2027-01-30", end_date: "2027-01-31" }, "post")), /<em[^>]*>1 notte</);
  const text = postText(wk);
  // Le date su una riga loro, con la maiuscola e le notti: dopo il «·» in minuscolo non si capivano (3/11).
  assert.deepStrictEqual(text.split("\n").slice(0, 2), ["🏔️ Dream Weekend al Sestriere", "📅 Da venerdì 11 a domenica 13 dicembre, 2 notti"], text.split("\n").slice(0, 2).join(" | "));
  assert.ok(text.includes("Dove: Hotel Fronte Piste, Sestriere") && text.includes("Iscrizioni: entro martedì 1 dicembre") && !/€|Acconto/.test(text), text);
  assert.match(postText({ ...wk, event_date: "2027-01-30", end_date: "2027-02-01" }), /\n📅 Da sabato 30 gennaio a lunedì 1 febbraio, 2 notti\n/);
  assert.match(postText({ ...wk, end_date: "2026-12-12" }), /\n📅 Da venerdì 11 a sabato 12 dicembre, 1 notte\n/);
  assert.strictEqual(postTemplate({ ...wk, postponed_reason: "maltempo" }, "post").postponed.word, "Rimandato");
  assert.deepStrictEqual(missingItems(wk), []);
  assert.deepStrictEqual(missingItems({ ...wk, end_date: null }), ["le date"]);
  assert.deepStrictEqual(missingItems({ kind: "weekend", title: "" }), ["il titolo o il sottotesto", "le date"]);

  // Un weekend senza titolo non dice «Evento».
  const untitled = drawPost(postTemplate({ kind: "weekend", title: "", subtitle: "Solo dettagli" }, "post"));
  assert.ok(untitled.includes(">Weekend</div>") && !untitled.includes(">Evento</div>"), "titolo di riserva del weekend");

  // L'anteprima c'è sempre: senza data la gita e il weekend hanno la tessera vuota che tiene il posto;
  // un evento senza data non ha tessera (la data è facoltativa).
  for (const k of ["gita", "weekend"]) assert.ok(drawPost(postTemplate({ kind: k, title: "" }, "post")).includes('<div class="tessera vuota">'), k);
  assert.ok(!drawPost(postTemplate({ kind: "evento", title: "X" }, "post")).includes("tessera"), "tessera vuota in un evento senza data");
}

// --- Logo del club (3/11) ---------------------------------------------------------
// Nelle grafiche solo il logo tondo ufficiale: blu sui fondi chiari e gialli, bianco con l'anello giallo su quelli scuri.
{
  const RECT = "trasparente-lettere", BLUE = 'src="logo-ufficiale-blu-tondo.svg"', WHITE = 'src="logo-ufficiale-tondo.svg"';
  const sponsor = (accent, dark = "#14202E") => ({ id: "S", name: "Prova", level: "Oro", logo: "a.png", color_dark: dark, color_light: "#FFFFFF", color_accent: accent });
  const campaign = { kind: "sponsor", title: "Prova", subtitle: "Testo", cta: "Scopri", sponsor_id: "S", photo: "data:image/jpeg;base64,AA" };
  const formats = (sp) => campaignFormats(campaign, sp, "2026/27");
  for (const accent of ["#E6AC34", "#FCCF02", "#084C8D", "#0B3D2E"])
    for (const [k, { html }] of Object.entries(formats(sponsor(accent)))) assert.ok(!html.includes(RECT), `${accent} ${k}: logo rettangolare`);
  assert.ok(!drawCover("Stagione", "sotto").includes(RECT) && drawCover("Stagione", "sotto").includes(BLUE), "copertina Facebook: logo tondo blu sul bianco");
  // Post, story e quadrati degli sponsor nei colori del club (31/12/2026): fondo blu, logo sempre blu sul giallo, qualunque
  // siano i colori dello sponsor, che restano negli angoli in basso. Solo la copertina ha il fondo dello sponsor (logo bianco).
  for (const [accent, dark] of [["#FCCF02", "#14202E"], ["#084C8D", "#0B3D2E"], ["#E4082C", "#24272B"]]) {
    const { cover, ...sheets } = formats(sponsor(accent, dark));
    for (const [k, { html }] of Object.entries(sheets)) {
      assert.ok(html.includes(BLUE) && !html.includes(WHITE), `${accent} ${k}: il logo del club deve essere quello blu`);
      assert.match(html, /^<div class="cv" style="[^"]*background:#084C8D/, `${accent} ${k}: il fondo non è il blu del club`);
      assert.ok(html.includes(`background:${accent};clip-path`) && html.includes(`background:${dark};clip-path`), `${accent} ${k}: mancano i colori dello sponsor`);
    }
    assert.ok(cover.html.includes(WHITE), `${accent}: copertina sul fondo scuro col logo bianco`);
  }
  // Un accento giallo come il nostro sembrerebbe del club: la fascia larga prende il colore scuro, la punta l'accento.
  const bandOf = (accent) => formats(sponsor(accent, "#111111")).foto.html.match(/background:(#\w{6});clip-path/g).map((x) => x.slice(11, 18)).filter((x) => [accent, "#111111"].includes(x))[0];
  assert.strictEqual(bandOf("#FFD700"), "#111111", "accento giallo: la fascia si confonde con quella del club");
  assert.strictEqual(bandOf("#E4082C"), "#E4082C");
  // In ogni formato di una campagna c'è sempre il logo tondo del club (3/11), anche nella story e nella copertina.
  const round = /src="logo-ufficiale-(blu-)?tondo\.svg"/;
  for (const sp of [sponsor("#FCCF02"), sponsor("#084C8D", "#0B3D2E"), { ...sponsor("#E4082C"), logo: null }])
    for (const [k, { html }] of Object.entries(formats(sp))) assert.ok(round.test(html), `${sp.color_accent} ${k}: manca il logo tondo del club`);
  // In ogni grafica del club, anche.
  for (const e of [{ kind: "gita", title: "X", event_date: "2027-01-17" }, { kind: "evento", title: "X" }, { kind: "weekend", title: "X", event_date: "2026-12-11", end_date: "2026-12-13" }])
    for (const html of [drawPost(postTemplate(e, "post")), drawPost(postTemplate(e, "story")), ...drawCarousel(postTemplate(e, "post"))])
      assert.ok(round.test(html), `${e.kind}: manca il logo tondo del club`);
  assert.ok(round.test(drawCalendar("Gennaio", [], "2027-01")) && round.test(drawCalendar("Gennaio", [], "2027-01", true)), "calendario senza logo tondo");
  // E il logo rettangolare non lo usa più nessuna pagina del sito.
  const fs = require("fs"), path = require("path");
  for (const dir of [__dirname, path.join(__dirname, "..", "ricerca")])
    for (const name of fs.readdirSync(dir).filter((n) => /\.(html|css|js)$/.test(n) && !n.startsWith("test-")))
      assert.ok(!/logo-ufficiale-trasparente/.test(fs.readFileSync(path.join(dir, name), "utf8")), `${name}: usa il logo rettangolare`);
  // E nemmeno nel resto delle grafiche.
  const trip = { kind: "gita", title: "Sestriere", event_date: "2027-01-17" };
  for (const html of [drawPost(postTemplate(trip, "post")), drawPost(postTemplate(trip, "story")), ...drawCarousel(postTemplate(trip, "post")), drawCalendar("Gennaio", [], "2027-01")])
    assert.ok(!html.includes(RECT), "logo rettangolare in una grafica");
}

// --- Elenco puntato nel sottotesto (3/11) -------------------------------------------
// Le righe che iniziano con «-» o «•» diventano un elenco con il puntino giallo; le altre restano testo.
{
  const wk = { kind: "weekend", title: "Sestriere", event_date: "2026-12-11", end_date: "2026-12-13",
    subtitle: "- Mezza pensione in camera doppia\n- Con o senza *skipass Vialattea*\n• Prezzi ridotti per ragazzi\nInfo in negozio" };
  for (const fmt of ["post", "story"]) {
    const html = drawPost(postTemplate(wk, fmt));
    const list = html.match(/<ul class="elenco">(.*?)<\/ul>/s);
    assert.ok(list, `${fmt}: le righe col trattino non sono un elenco`);
    assert.strictEqual((list[1].match(/<li>/g) || []).length, 3, `${fmt}: le voci dell'elenco`);
    assert.ok(list[1].includes('<i class="punto"></i><span>Mezza pensione in camera doppia</span>'), `${fmt}: la voce col suo puntino`);
    assert.ok(list[1].includes("Con o senza <b>skipass Vialattea</b>"), `${fmt}: l'evidenza dentro la voce`);
    assert.ok(!/>\s*[-•] /.test(list[1]), `${fmt}: il trattino è rimasto nel testo`);
    assert.ok(html.includes("<p>Info in negozio</p>"), `${fmt}: la riga senza trattino resta testo`);
  }
  // Senza trattini il sottotesto resta com'era, e i trattini in mezzo alla riga non contano.
  const plain = { kind: "evento", title: "X", subtitle: "Ritrovo alle 8 - partenza alle 9\nSeconda riga" };
  assert.ok(!drawPost(postTemplate(plain, "post")).includes("elenco") && drawPost(postTemplate(plain, "post")).includes("<p>Ritrovo alle 8 - partenza alle 9\nSeconda riga</p>"));
  // Nel testo del post le voci prendono il puntino «•».
  assert.ok(postText(wk).includes("• Mezza pensione in camera doppia\n• Con o senza skipass Vialattea\n• Prezzi ridotti per ragazzi"), postText(wk));
}

// --- Hashtag (dal 26/11/2026 al massimo 5, il limite di Instagram e Facebook) --------------------------------
// Fissi #sciclubdonboscoasti #sci #montagna (26/11/2026), poi due della località (nome e comprensorio); senza località
// quelli del tipo di post.
{
  const tags = (ev) => postText(ev).trim().split("\n").pop();
  const each = [
    [{ kind: "gita", title: "Sestriere", event_date: "2027-01-17" }, "#sciclubdonboscoasti #sci #montagna #sestriere #vialattea"],
    [{ kind: "gita", title: "Val Thorens", event_date: "2027-01-17" }, "#sciclubdonboscoasti #sci #montagna #valthorens #3vallees"],
    [{ kind: "gita", title: "Cervinia\nValtournenche", event_date: "2027-01-17" }, "#sciclubdonboscoasti #sci #montagna #cervinia #matterhornskiparadise"],
    [{ kind: "gita", title: "La Thuile", event_date: "2027-01-17" }, "#sciclubdonboscoasti #sci #montagna #lathuile #espacesanbernardo"],
    [{ kind: "gita", title: "Pila", event_date: "2027-01-17" }, "#sciclubdonboscoasti #sci #montagna #pila #valledaosta"],
    [{ kind: "gita", title: "Alpe Devero", event_date: "2027-01-17" }, "#sciclubdonboscoasti #sci #montagna #alpedevero #neve"],
    [{ kind: "weekend", title: "Dream Weekend", place: "*Hotel Fronte Piste, Sestriere*", event_date: "2026-12-11", end_date: "2026-12-13" },
      "#sciclubdonboscoasti #sci #montagna #sestriere #vialattea"],
    [{ kind: "evento", title: "Presentazione della stagione", place: "Way Assauto, Asti", event_date: "2026-11-25" },
      "#sciclubdonboscoasti #sci #montagna #snowboard #sciclub"],
  ];
  for (const [ev, wanted] of each) assert.strictEqual(tags(ev), wanted, `hashtag di ${ev.title}`);
  for (const [ev] of each) assert.ok(tags(ev).split(" ").length <= 5, `più di 5 hashtag: ${tags(ev)}`);
  assert.ok(!tags({ kind: "evento", title: "Cena", place: "Asti" }).includes("#vialattea"), "hashtag di una località in un evento ad Asti");
}

// --- La stella con una scritta (richiesta del 3/12/2026) ------------------------
// Ogni gita, evento o weekend può avere una stella come quella del corso, con una scritta scelta da chi
// pubblica («Maestro gratis»), nel colore del giorno della gita (degli eventi per eventi e weekend), con la
// scritta bianca o blu, quella che si legge meglio. Vuota = nessuna stella. Con il corso le stelle sono due.
{
  setTripColors({ 2: "#B3261E", 6: "#084C8D", 0: "#FCCF02" });
  const star = (html) => (/<div class="stella scritta"[^>]*>[\s\S]*?<\/div><\/div><\/div>/.exec(html) || [""])[0];
  const ev = { kind: "gita", title: "Sestriere", event_date: "2026-12-13", stops: [["6:30", "Asti"]], course: false, star_text: "  Maestro gratis  " };
  assert.strictEqual(postTemplate(ev, "post").stella, "Maestro gratis", "la scritta della stella, senza spazi attorno");
  assert.strictEqual(postTemplate({ ...ev, star_text: "   " }, "post").stella, "", "scritta vuota");
  for (const fmt of ["post", "story"]) {
    const html = drawPost(postTemplate(ev, fmt));
    assert.ok(star(html).includes(">Maestro gratis<"), `${fmt}: manca la stella con la scritta`);
    // Domenica: la stella gialla, la scritta blu scuro.
    assert.ok(star(html).includes('fill="#FCCF02"') && star(html).includes("color:#06396A"), `${fmt}: colore della domenica ${star(html).slice(0, 300)}`);
    assert.ok(!html.includes('class="stella"'), `${fmt}: la coccarda del corso senza corso`);
    assert.ok(!drawPost(postTemplate({ ...ev, star_text: null }, fmt)).includes("stella"), `${fmt}: stella senza scritta`);
    // Con il corso: due stelle, la coccarda verde e quella con la scritta.
    const both = drawPost(postTemplate({ ...ev, course: true }, fmt));
    assert.ok(both.includes('class="stella"') && star(both).includes(">Maestro gratis<"), `${fmt}: corso e scritta insieme`);
  }
  // Sabato blu con la scritta bianca, martedì rosso con la scritta bianca.
  assert.ok(star(drawPost(postTemplate({ ...ev, event_date: "2026-12-12" }, "post"))).includes('fill="#084C8D"'), "sabato blu");
  assert.ok(star(drawPost(postTemplate({ ...ev, event_date: "2026-12-12" }, "post"))).includes("color:#FFFFFF"), "sabato scritta bianca");
  assert.ok(star(drawPost(postTemplate({ ...ev, event_date: "2026-12-15" }, "post"))).includes('fill="#B3261E"'), "martedì rosso");
  // Il colore segue i giorni di gita delle impostazioni (trip_days).
  setTripColors({ 2: "#B3261E", 6: "#084C8D", 0: "#147A45" });
  assert.ok(star(drawPost(postTemplate(ev, "post"))).includes('fill="#147A45"'), "colore della domenica cambiato nelle impostazioni");
  setTripColors({ 2: "#B3261E", 6: "#084C8D", 0: "#FCCF02" });
  // Eventi e weekend: il colore degli eventi.
  setEventColor("#7A1FA2");
  for (const kind of ["cena", "weekend"]) {
    const html = drawPost(postTemplate({ kind, title: "Prova", event_date: "2026-12-11", end_date: kind === "weekend" ? "2026-12-13" : null, star_text: "Posti limitati" }, "post"));
    assert.ok(star(html).includes(">Posti limitati<") && star(html).includes('fill="#7A1FA2"'), `${kind}: stella nel colore degli eventi`);
  }
  setEventColor("#084C8D");
  // La scritta è testo, mai HTML.
  assert.ok(star(drawPost(postTemplate({ ...ev, star_text: "<b>Gratis</b>" }, "post"))).includes("&lt;b&gt;Gratis&lt;/b&gt;"), "scritta non protetta");
  // Il colore scelto nel post (star_color, 3/12/2026) vince su quello del giorno; solo #RRGGBB, altrimenti il giorno.
  assert.strictEqual(postTemplate({ ...ev, star_color: "#7a1fa2" }, "post").coloreStella, "#7A1FA2", "colore scelto");
  assert.ok(star(drawPost(postTemplate({ ...ev, star_color: "#7A1FA2" }, "post"))).includes('fill="#7A1FA2"'), "stella nel colore scelto");
  assert.ok(star(drawPost(postTemplate({ ...ev, star_color: "#7A1FA2" }, "post"))).includes("color:#FFFFFF"), "scritta bianca sul viola");
  assert.ok(star(drawPost(postTemplate({ ...ev, star_color: "#FFFFFF" }, "post"))).includes("color:#06396A"), "scritta blu sul bianco");
  for (const wrong of ["red", "#FFF", "#7A1FA2;background:url(x)", "", null]) {
    assert.strictEqual(postTemplate({ ...ev, star_color: wrong }, "post").coloreStella, null, `colore non valido: ${wrong}`);
    assert.ok(star(drawPost(postTemplate({ ...ev, star_color: wrong }, "post"))).includes('fill="#FCCF02"'), `colore non valido usato: ${wrong}`);
  }
  // Anche nella seconda pagina del carosello.
  assert.ok(star(drawCarousel(postTemplate(ev, "post"))[1]).includes(">Maestro gratis<"), "carosello senza stella");
}

// --- Quota in evidenza e colori di stella e quota nelle impostazioni (richiesta del 3/12/2026) -----------
// La quota può stare in un cartellino a destra del titolo (price_tag): fuori dalla colonna del testo, che perde la
// riga «Quota» e non cambia dimensione. I colori della stella e del cartellino si scelgono in Impostazioni per
// ogni giorno di gita e per eventi e weekend; il post può sceglierne uno suo (star_color, price_color).
{
  setTripColors({ 2: "#B3261E", 6: "#084C8D", 0: "#FCCF02" });
  setBadgeColors({ days: {}, event: {} });
  const tag = (html) => (/<div class="cartellino"[\s\S]*?<\/div><\/div>/.exec(html) || [""])[0];
  const star = (html) => (/<div class="stella scritta"[^>]*>[\s\S]*?<\/div><\/div><\/div>/.exec(html) || [""])[0];
  const facts = (html) => (/<div class="fatti">[\s\S]*?(?=<div class="isc">)/.exec(html) || [""])[0];
  const ev = { kind: "gita", title: "Sestriere", event_date: "2026-12-13", stops: [["6:30", "Asti"]], prices: [[null, "€ 50"]], course: false,
    star_text: "Maestro gratis", price_tag: true };
  for (const fmt of ["post", "story"]) {
    const html = drawPost(postTemplate(ev, fmt));
    assert.ok(tag(html).includes(">€ 50<") && tag(html).includes(">Quota<"), `${fmt}: manca il cartellino della quota ${tag(html)}`);
    assert.ok(!/Quota/.test(facts(html)), `${fmt}: la riga Quota resta nel testo`);
    // Di partenza giallo con la scritta blu scuro.
    assert.ok(tag(html).includes("background:#FCCF02") && tag(html).includes("color:#06396A"), `${fmt}: colore del cartellino ${tag(html).slice(0, 200)}`);
    const plain = drawPost(postTemplate({ ...ev, price_tag: false }, fmt));
    assert.ok(!plain.includes('class="cartellino"') && /Quota/.test(facts(plain)), `${fmt}: senza cartellino la quota resta nel testo`);
  }
  assert.ok(!drawPost(postTemplate({ ...ev, show_price: false }, "post")).includes('class="cartellino"'), "prezzo nascosto: niente cartellino");
  assert.ok(!drawPost(postTemplate({ ...ev, prices: [] }, "post")).includes('class="cartellino"'), "senza prezzi: niente cartellino");
  // Due prezzi: uno sotto l'altro; un evento scrive il nome del prezzo al posto di «Quota».
  assert.ok(/>€ 50<[\s\S]*>€ 40 under 14</.test(tag(drawPost(postTemplate({ ...ev, prices: [[null, "€ 50"], [null, "€ 40 under 14"]] }, "post")))), "due prezzi");
  assert.strictEqual((tag(drawPost(postTemplate({ ...ev, prices: [[null, "€ 50"], [null, "€ 40 under 14"]] }, "post"))).match(/>Quota</g) || []).length, 1, "«Quota» una volta sola");
  const dinner = tag(drawPost(postTemplate({ kind: "cena", title: "Cena", event_date: "2026-12-11", prices: [["Soci", "€ 30"]], price_tag: true }, "post")));
  assert.ok(dinner.includes(">Soci<") && dinner.includes(">€ 30<"), `evento: nome del prezzo ${dinner}`);
  assert.ok(tag(drawPost(postTemplate({ ...ev, prices: [[null, "<b>€ 5</b>"]] }, "post"))).includes("&lt;b&gt;€ 5&lt;/b&gt;"), "prezzo non protetto");
  // Colori delle impostazioni: per giorno di gita e per eventi e weekend.
  setBadgeColors({ days: { 0: { star: "#147A45", price: "#B3261E" } }, event: { star: "#7A1FA2", price: "#FFFFFF" } });
  let html = drawPost(postTemplate(ev, "post"));
  assert.ok(star(html).includes('fill="#147A45"'), "stella nel colore della domenica scelto nelle impostazioni");
  assert.ok(tag(html).includes("background:#B3261E") && tag(html).includes("color:#FFFFFF"), "cartellino nel colore della domenica");
  html = drawPost(postTemplate({ ...ev, event_date: "2026-12-12" }, "post"));
  assert.ok(star(html).includes('fill="#084C8D"') && tag(html).includes("background:#FCCF02"), "sabato senza impostazioni: giorno e giallo");
  html = drawPost(postTemplate({ kind: "cena", title: "Cena", event_date: "2026-12-11", prices: [[null, "€ 30"]], price_tag: true, star_text: "Posti limitati" }, "post"));
  assert.ok(star(html).includes('fill="#7A1FA2"') && tag(html).includes("background:#FFFFFF") && tag(html).includes("color:#06396A"), "eventi: colori delle impostazioni");
  // Il colore scelto nel post vince sulle impostazioni; solo #RRGGBB.
  html = drawPost(postTemplate({ ...ev, star_color: "#5B2A86", price_color: "#c2410c" }, "post"));
  assert.ok(star(html).includes('fill="#5B2A86"') && tag(html).includes("background:#C2410C"), "colori del post");
  assert.strictEqual(postTemplate({ ...ev, price_color: "#C2410C;x" }, "post").colorePrezzo, null, "colore del cartellino non valido");
  assert.ok(tag(drawPost(postTemplate({ ...ev, price_color: "url(x)" }, "post"))).includes("background:#B3261E"), "colore non valido: quello delle impostazioni");
  // Valori non validi nelle impostazioni non si usano.
  setBadgeColors({ days: { 0: { star: "red", price: "#FFF;" } }, event: {} });
  html = drawPost(postTemplate(ev, "post"));
  assert.ok(star(html).includes('fill="#FCCF02"') && tag(html).includes("background:#FCCF02"), "impostazioni non valide");
  setBadgeColors({ days: {}, event: {} });
  // Anche nella seconda pagina del carosello.
  assert.ok(tag(drawCarousel(postTemplate(ev, "post"))[1]).includes(">€ 50<"), "carosello senza cartellino");
}

// Il titolo si restringe fino a entrare o segnala che supera lo spazio minimo.
const titolo = {
  style: { fontSize: "48px" },
  get scrollWidth() { return parseFloat(this.style.fontSize) * 10; },
  clientWidth: 440
};
const anteprima = { querySelectorAll: selettore => selettore === "[data-fit]" ? [titolo] : [] };

assert.strictEqual(fit(anteprima), false);
assert.strictEqual(titolo.style.fontSize, "44px");
titolo.clientWidth = 390;
assert.strictEqual(fit(anteprima), true);
assert.strictEqual(titolo.style.fontSize, "40px");

// Il contenuto può superare il riquadro di 6 px, senza scendere sotto la scala minima.
const contenuto = {
  dataset: { adatta: "0.9" },
  style: { setProperty(nome, valore) { this[nome] = valore; } },
  closest: () => ({ querySelectorAll: () => [] }),
  get scrollHeight() { return 100 * (this.style["--s"] ?? 1); },
  clientHeight: 90
};
const riquadro = { querySelectorAll: selettore => selettore === "[data-adatta]" ? [contenuto] : [] };
assert.strictEqual(fit(riquadro), false);
assert.strictEqual(contenuto.style["--s"], 0.96);
contenuto.clientHeight = 80;
assert.strictEqual(fit(riquadro), true);
assert.strictEqual(contenuto.style["--s"], 0.9);

// La meta può andare su due righe. La stella deve segnalare la terza anche al corpo minimo.
const meta = {
  dataset: { righe: "2", due: "52" },
  style: { "--t": "56px", setProperty(nome, valore) { this[nome] = valore; } },
  get offsetHeight() { return parseFloat(this.style["--t"]) > 50 ? 90 : 60; },
  scrollWidth: 100, clientWidth: 100
};
const stella = { style: { fontSize: "24px" }, offsetHeight: 90, scrollWidth: 100, clientWidth: 100 };
global.getComputedStyle = elemento => ({ lineHeight: "30px", getPropertyValue: nome => elemento.style[nome] });
try {
  assert.strictEqual(fit({ querySelectorAll: s => s === "[data-righe]" ? [meta] : [] }), false);
  assert.strictEqual(meta.style["--t"], "50px");
  assert.strictEqual(fit({ querySelectorAll: s => s === "[data-stella]" ? [stella] : [] }), true);
  assert.strictEqual(stella.style.fontSize, "20px");
} finally {
  delete global.getComputedStyle;
}

console.log("social: tutti i controlli passati");

// Le date restano riconoscibili quando si condividono calendari di mesi diversi.
for (const story of [false, true]) {
  const html = drawCalendar("Calendario", [["g0", "03/01", "Pila", true], ["g2", "05/01", "Sestriere", false]], "2027-01", story);
  assert.ok(html.includes(">Dom 3/01<") && html.includes(">Mar 5/01<"), "giorno senza zero iniziale e mese completo");
  assert.ok(html.includes('class="avviso-meteo" data-avviso-meteo'), "avviso meteo nel calendario");
  assert.ok(html.includes("Gite e mete<br>soggette alle<br>condizioni<br>meteo e di<br>innevamento"), "dicitura meteo completa: gite e mete");
  const febbraio = drawCalendar("Febbraio", [["g6", "06/02", "Pila", false]], "2027-02", story);
  assert.ok(febbraio.includes(">Sab 6/02<"), "mese della singola data");
}
assert.ok(!drawPost(postTemplate({ kind: "gita", title: "Pila", event_date: "2027-01-03" }, "post")).includes('class="avviso-meteo"'), "avviso riservato ai calendari");
