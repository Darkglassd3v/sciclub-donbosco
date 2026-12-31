// Prove della logica del bot Telegram (node supabase/functions/bot-telegram/test-logica.mjs): comandi, chat non
// abilitate, testi delle risposte. Il database e Telegram non ci sono: li sostituisce `db` finto.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { rispondi, pulisci, dividi, telefonoDaChiamare, chiaveTelefono } from "./logica.js";

const PULSANTI = [["Tessere libere", "Numero di telefono"], ["Abbonamento martedì", "Abbonamento sabato"],
  ["Abbonamento domenica", "Abbonamento jolly"]];
const ABBONATI = {
  MARTEDI: [{ card_number: "30", last_name: "BIANCHI", first_name: "ANNA", trips_used: 5, trips_left: 0 },
    { card_number: "21", last_name: "ROSSI", first_name: "MARIO", trips_used: 2, trips_left: 3 },
    { card_number: null, last_name: "VERDI", first_name: "<b>", trips_used: 1, trips_left: 1 }],
  JOLLY: [{ card_number: "40", last_name: "NERI", first_name: "LUCA", trips_used: 0, trips_left: 5 },
    { card_number: "41", last_name: "NERI", first_name: "SARA", trips_used: 5, trips_left: 0 }],
};
const chiamate = [];
const db = {
  abilitata: async (chat) => chat === 42,
  liberi: async (quanti) => { chiamate.push(["liberi", quanti]); return [22, 25, 26]; },
  cerca: async (testo) => {
    chiamate.push(["cerca", testo]);
    if (testo === "nessuno") return [];
    return [{ card_number: "21", last_name: "ROSSI", first_name: "MARIO", phone: "333 1111111", payer_name: null, payer_phone: null, enrolled: true },
      { card_number: null, last_name: "ROSSI", first_name: "LUCA", phone: null, payer_name: "ROSSI MARIO", payer_phone: "333 1111111", enrolled: false }];
  },
  abbonati: async (giorno) => { chiamate.push(["abbonati", giorno]); return ABBONATI[giorno] ?? []; },
  registra: async (chat, testo, ok) => chiamate.push(["registra", chat, testo, ok]),
};

// Abilitare col numero di telefono (26/11/2026): la chat non abilitata riceve il pulsante «Condividi il mio
// numero»; il numero condiviso, se è proprio di chi scrive e sta nella lista, abilita la chat.
db.abilitaDaTelefono = async (chat, telefono) => { chiamate.push(["abilita", chat, telefono]); return telefono === "393331234567" ? "MARIO" : null; };
let a = await rispondi({ chat: 7, testo: "/start" }, db);
assert.equal(a.chiediContatto, true);
assert.match(a.testo, /Condividi il mio numero/);
a = await rispondi({ chat: 7, mittente: 70, contatto: { telefono: "393331234567", utente: 99 } }, db);
assert.match(a.testo, /solo il tuo numero/);
assert.ok(!chiamate.some(([c]) => c === "abilita"), "contatto di un altro: abilitata la chat");
a = await rispondi({ chat: 7, mittente: 70, contatto: { telefono: "393331234567", utente: 70 } }, db);
assert.deepEqual(chiamate.find(([c]) => c === "abilita"), ["abilita", 7, "393331234567"]);
assert.match(a.testo, /Ciao MARIO/);
assert.match(a.testo, /\/liberi/);
a = await rispondi({ chat: 8, mittente: 80, contatto: { telefono: "3330000000", utente: 80 } }, db);
assert.match(a.testo, /non è fra quelli abilitati/);
assert.match(a.testo, /\b8\b/);
chiamate.length = 0;

// Chat non abilitata: dice solo il numero della chat, da dare all'amministratore, e non chiama il database.
let r = (await rispondi({ chat: 7, testo: "/liberi" }, db)).testo;
assert.match(r, /non è abilitata/);
assert.match(r, /\b7\b/);
assert.ok(!chiamate.some(([c]) => c === "liberi" || c === "cerca"), "chat non abilitata: interrogato il database");
assert.deepEqual(chiamate.at(-1), ["registra", 7, "/liberi", false]);

// /start e /aiuto: i comandi.
r = (await rispondi({ chat: 42, testo: "/start" }, db)).testo;
assert.match(r, /\/liberi/);
assert.match(r, /\/telefono/);

// /liberi: solo i primi 3 numeri liberi, compresi i buchi prima dell'ultimo assegnato.
r = (await rispondi({ chat: 42, testo: "/liberi" }, db)).testo;
assert.deepEqual(chiamate.find(([c]) => c === "liberi"), ["liberi", 3]);
assert.match(r, /22, 25, 26/);

// /telefono con un cognome: righe con tessera, nome e telefono; senza telefono quello di chi paga.
r = (await rispondi({ chat: 42, testo: "/telefono rossi" }, db)).testo;
assert.deepEqual(chiamate.find(([c]) => c === "cerca"), ["cerca", "rossi"]);
assert.match(r, /🟢 <b>ROSSI MARIO<\/b>\n🎫 Tessera <b>21<\/b>\n📞 › <b>\+393331111111<\/b>/);
assert.match(r, /🔴 <b>ROSSI LUCA<\/b>\nNon iscritto quest'anno\nnessun telefono, paga ROSSI MARIO:\n📞 › <b>\+393331111111<\/b>/);
assert.doesNotMatch(r, /🔴[^\n]*🎫/);
const precedente = { ...db, cerca: async () => [{ card_number: "9", last_name: "VERDI", first_name: "ANNA", enrolled: false }] };
r = (await rispondi({ chat: 42, testo: "/telefono verdi" }, precedente)).testo;
assert.match(r, /🔴 <b>VERDI ANNA<\/b>\nNon iscritto quest'anno\nnessun telefono/);
assert.doesNotMatch(r, /🎫|Tessera <b>9/);

// Nome scritto senza comando: vale come /telefono. Nessun risultato e testo troppo corto.
r = (await rispondi({ chat: 42, testo: "nessuno" }, db)).testo;
assert.match(r, /Nessun socio/);
r = (await rispondi({ chat: 42, testo: "/telefono a" }, db)).testo;
assert.match(r, /almeno 2 lettere/);

// Il testo dei soci va in HTML di Telegram: niente tag dai nomi.
const sporco = { ...db, cerca: async () => [{ card_number: "1", last_name: "<b>X", first_name: "&Y", phone: "1", enrolled: true }] };
r = (await rispondi({ chat: 42, testo: "/telefono xx" }, sporco)).testo;
assert.ok(r.includes("&lt;b&gt;X &amp;Y"), r);

// Risposte cancellate dopo 10 minuti (dalla 3.15.3): la pulizia prende dal database le risposte scadute e le
// cancella su Telegram una per una; una che non si cancella (già tolta a mano, più di 48 ore) non ferma le altre.
// Dal 31/12/2026 un errore passeggero (Telegram fermo, troppe richieste) rimette il messaggio fra quelli da cancellare.
const cancellate = [], riprovate = [];
const esito = await pulisci(
  { risposteScadute: async (minuti) => { cancellate.push(["minuti", minuti]);
      return [5, 6, 8].map((message_id) => ({ chat_id: 42, message_id })).concat({ chat_id: 7, message_id: 9 }); },
    ricordaRisposta: async (chat, id) => riprovate.push([chat, id]) },
  { cancella: async (chat, id) => {
      if (id === 6) throw Object.assign(new Error("message to delete not found"), { definitivo: true });
      if (id === 8) throw new Error("Too Many Requests");
      cancellate.push([chat, id]); } });
assert.deepEqual(cancellate, [["minuti", 10], [42, 5], [7, 9]]);
assert.deepEqual(riprovate, [[42, 8]], "si riprova solo dopo un errore passeggero");
assert.deepEqual(esito, { cancellate: 2, errori: 2 });

// Telefoni da toccare per chiamare (dalla 3.15.4): Telegram li riconosce solo in formato internazionale e senza
// spazi; con un prefisso diverso da +39 il numero resta com'è scritto, senza spazi.
assert.equal(telefonoDaChiamare("333 1111111"), "+393331111111");
assert.equal(telefonoDaChiamare("336000000"), "+39336000000");
assert.equal(telefonoDaChiamare("+39 333 1111111"), "+393331111111");
assert.equal(telefonoDaChiamare("0039 333 1111111"), "+393331111111");
assert.equal(telefonoDaChiamare("393331111111"), "+393331111111");
assert.equal(telefonoDaChiamare("0141 123456"), "+390141123456");
assert.equal(telefonoDaChiamare("+41 79 123 45 67"), "+41791234567");
assert.equal(telefonoDaChiamare("0041 79 123 45 67"), "+41791234567");
assert.equal(telefonoDaChiamare("12"), "12");

// Pulsanti (dalla 3.15.8): alla chat abilitata il bot mostra sempre «Tessere libere» e «Numero di telefono» al posto
// della tastiera. Li manda il benvenuto, che resta; le altre risposte non toccano la tastiera (dal 31/12/2026). Toccarli manda al bot il loro testo. «Tessere libere» vale /liberi, «Numero di telefono» chiede il
// nome e il messaggio dopo (un nome scritto senza comando) fa la ricerca. I comandi con «/» restano.
chiamate.length = 0;
let p = await rispondi({ chat: 42, testo: "/start" }, db);
assert.deepEqual(p.menu, PULSANTI, "a /start mancano i pulsanti");
p = await rispondi({ chat: 42, testo: "Tessere libere" }, db);
assert.match(p.testo, /22, 25, 26/);
assert.deepEqual(chiamate.find(([c]) => c === "liberi"), ["liberi", 3]);
assert.ok(!p.menu && !p.chiediContatto, "la risposta cambia la tastiera");
p = await rispondi({ chat: 42, testo: "Numero di telefono" }, db);
assert.match(p.testo, /cognome/i);
assert.ok(!chiamate.some(([c, t]) => c === "cerca" && /numero di telefono/i.test(t)), "«Numero di telefono» cercato come nome");
p = await rispondi({ chat: 42, testo: "rossi" }, db);
assert.match(p.testo, /ROSSI MARIO/);
assert.ok(!p.menu && !p.chiediContatto, "la ricerca cambia la tastiera");
// La chat non abilitata non ha i pulsanti: ha quello del numero.
p = await rispondi({ chat: 7, testo: "/start" }, db);
assert.ok(!p.menu && p.chiediContatto);
// Abilitata col numero: subito i pulsanti.
p = await rispondi({ chat: 7, mittente: 70, contatto: { telefono: "393331234567", utente: 70 } }, db);
assert.deepEqual(p.menu, PULSANTI, "appena abilitata mancano i pulsanti");

// Cosa si cancella dopo 10 minuti: dal 31/12/2026 ogni risposta (prima restavano «Scrivi il cognome…», l'aiuto e gli
// errori), anche alle chat non abilitate. Resta solo il benvenuto, quello con `menu`: Telegram toglie i pulsanti insieme
// al messaggio che li ha mostrati. index.ts ricorda tutto ciò che non ha `menu`, e ogni messaggio del volontario.
for (const t of ["rossi", "Tessere libere", "/liberi", "nessuno", "Abbonamento martedì", "Abbonamento", "Numero di telefono",
  "/telefono a", "/aiuto", "/boh"]) {
  assert.ok(!(await rispondi({ chat: 42, testo: t }, db)).menu, `«${t}»: la risposta non si cancella`);
}
for (const t of ["/start", "/START", "/start@SciClubBot"]) assert.deepEqual((await rispondi({ chat: 42, testo: t }, db)).menu, PULSANTI, `«${t}»: mancano i pulsanti`);
assert.ok(!(await rispondi({ chat: 7, testo: "/start" }, db)).menu);

// Accesso tolto dalla pagina «Bot Telegram» (dalla 3.16): il bot ricontrolla la chat a ogni messaggio, quindi
// quello dopo la revoca non riceve dati né pulsanti, nemmeno il cognome scritto subito dopo «Numero di telefono».
const tolte = new Set();
const abilitataPrima = db.abilitata;
db.abilitata = async (chat) => !tolte.has(chat) && abilitataPrima(chat);
p = await rispondi({ chat: 42, testo: "Numero di telefono" }, db);
assert.match(p.testo, /cognome/i);
tolte.add(42);
chiamate.length = 0;
for (const t of ["rossi", "/liberi", "Tessere libere", "/start"]) {
  p = await rispondi({ chat: 42, testo: t }, db);
  assert.match(p.testo, /non è abilitata/, `«${t}» dopo la revoca: risposto come a una chat abilitata`);
  assert.ok(!p.menu, `«${t}» dopo la revoca: restano i pulsanti`);
}
assert.ok(!chiamate.some(([c]) => c === "liberi" || c === "cerca"), "chat tolta: interrogato il database");
db.abilitata = abilitataPrima;

// Solo chat private (dalla 3.16): in un gruppo abilitato ogni membro leggerebbe i telefoni dei soci, e il bot non
// potrebbe cancellare i messaggi degli altri. Nessun dato e nessuna domanda al database.
chiamate.length = 0;
p = await rispondi({ chat: 42, privata: false, testo: "/liberi" }, db);
assert.match(p.testo, /chat privata/);
assert.ok(!p.menu && !p.chiediContatto, "in un gruppo: pulsanti mostrati");
assert.equal(chiamate.length, 0, "in un gruppo: interrogato il database");

// Il numero condiviso finisce nel registro con l'esito vero: abilitata o no (la pagina «Ultime domande» lo mostra).
chiamate.length = 0;
await rispondi({ chat: 7, mittente: 70, contatto: { telefono: "393331234567", utente: 70 } }, db);
assert.deepEqual(chiamate.find(([c]) => c === "registra"), ["registra", 7, "(numero condiviso)", true], "attivazione registrata come rifiutata");
chiamate.length = 0;
await rispondi({ chat: 8, mittente: 80, contatto: { telefono: "3330000000", utente: 80 } }, db);
assert.deepEqual(chiamate.find(([c]) => c === "registra"), ["registra", 8, "(numero condiviso)", false]);
// Se il database non risponde, il tentativo resta comunque nel registro.
chiamate.length = 0;
const abilitaPrima = db.abilitaDaTelefono;
db.abilitaDaTelefono = async () => { throw new Error("database assente"); };
await assert.rejects(rispondi({ chat: 9, mittente: 90, contatto: { telefono: "3331234567", utente: 90 } }, db));
assert.deepEqual(chiamate.find(([c]) => c === "registra"), ["registra", 9, "(numero condiviso)", false], "tentativo non registrato");
db.abilitaDaTelefono = abilitaPrima;

// Di chi è un numero (dalla 3.30.0, 9/12/2026): chi riceve una chiamata da un numero sconosciuto lo scrive com'è,
// anche dopo /telefono o dopo il pulsante «Numero di telefono»; la ricerca va al database col testo scritto e la
// risposta dice di chi è il numero. Cinque cifre o meno non sono un telefono: restano la ricerca per nome.
chiamate.length = 0;
p = await rispondi({ chat: 42, testo: "+39 333 111 1111" }, db);
assert.deepEqual(chiamate.find(([c]) => c === "cerca"), ["cerca", "+39 333 111 1111"]);
assert.match(p.testo, /^Il numero <b>\+393331111111<\/b> è di:\n🟢 <b>ROSSI MARIO<\/b>\n🎫 Tessera <b>21<\/b>/);
assert.ok(!p.menu, "la risposta col numero e i nomi non si cancella");
r = (await rispondi({ chat: 42, testo: "/telefono 0039 333.111.1111" }, db)).testo;
assert.match(r, /^Il numero <b>\+393331111111<\/b> è di:/);
r = (await rispondi({ chat: 42, testo: "0141/123456" }, { ...db, cerca: async () => [] })).testo;
assert.match(r, /Nessun socio ha il numero <b>\+390141123456<\/b>/);
// Solo un pezzo del numero: la risposta lo ripete com'è, non come un numero intero col +39 davanti.
r = (await rispondi({ chat: 42, testo: "111 1111" }, db)).testo;
assert.match(r, /^Il numero <b>1111111<\/b> è di:/, "un pezzo di numero non diventa un numero intero col +39");
r = (await rispondi({ chat: 42, testo: "12345" }, db)).testo;
assert.match(r, /almeno 2 lettere/);
r = (await rispondi({ chat: 42, testo: "/start" }, db)).testo;
assert.match(r, /di chi è/, "l'aiuto non dice che si può scrivere un numero");
assert.match((await rispondi({ chat: 42, testo: "Numero di telefono" }, db)).testo, /numero/, "la domanda dopo il pulsante non dice del numero");

// Link WhatsApp (richiesta del 9/12/2026): sotto ogni telefono, wa.me col prefisso internazionale senza + né 00.
// La chiamata e la chat hanno simboli diversi; il verde indica solo chi è iscritto quest'anno.
r = (await rispondi({ chat: 42, testo: "/telefono rossi" }, db)).testo;
assert.match(r, /🟢 <b>ROSSI MARIO<\/b>\n🎫 Tessera <b>21<\/b>\n📞 › <b>\+393331111111<\/b>\n<a href="https:\/\/wa\.me\/393331111111">💬 › APRI CHAT WHATSAPP<\/a>/);
assert.match(r, /paga ROSSI MARIO:\n📞 › <b>\+393331111111<\/b>\n<a href="https:\/\/wa\.me\/393331111111">💬 › APRI CHAT WHATSAPP<\/a>/);
assert.match(r, /WHATSAPP<\/a>\n\n\S/, "manca la riga vuota fra un socio e l'altro");
// Con 5 soci l'avviso finale sta staccato dall'ultimo «WHATSAPP» (review del 10/12/2026).
const cinque = { ...db, cerca: async () => Array.from({ length: 5 }, (_, i) => ({ card_number: String(i + 1), last_name: "ROSSI",
  first_name: `N${i}`, phone: "3331111111", enrolled: true })) };
assert.match((await rispondi({ chat: 42, testo: "rossi" }, cinque)).testo, /WHATSAPP<\/a>\n\n\(solo i primi 5/);
assert.match((await rispondi({ chat: 42, testo: "3331111111" }, cinque)).testo, /WHATSAPP<\/a>\n\n\(solo i primi 5/);
const estero = { ...db, cerca: async () => [{ card_number: "5", last_name: "BIANCHI", first_name: "ANNA", phone: "0041 79 123 45 67", enrolled: true }] };
assert.match((await rispondi({ chat: 42, testo: "bianchi" }, estero)).testo, /<a href="https:\/\/wa\.me\/41791234567">💬 › APRI CHAT WHATSAPP<\/a>/);
// Un numero inutilizzabile non ha il link: aprirebbe WhatsApp a vuoto.
assert.ok(!(await rispondi({ chat: 42, testo: "/telefono xx" }, sporco)).testo.includes("wa.me"), "link WhatsApp per un numero di una cifra");

// Il bot riconosce un telefono come le pagine Elenco soci e Cerca socio (phoneKey() di ricerca/comune.js, uguale a
// quella di web/shared.js): se una delle copie cambia, bot e pagine troverebbero soci diversi con lo stesso numero.
const comune = readFileSync(new URL("../../../ricerca/comune.js", import.meta.url), "utf8");
const phoneKey = (0, eval)(`(() => { ${comune.match(/^function phoneKey\([\s\S]*?^}/m)[0]}; return phoneKey; })()`);
for (const t of ["333 123 4567", "+39 333 123 4567", "0039 333.123.4567", "393331234567", "3931234567", "0141/123456",
  "(0141) 12 34 56", "+41 79 123 45 67", "111 1111", "12345", "rossi 333123", "", "+39", "00 39 333 1234567"]) {
  assert.equal(chiaveTelefono(t), phoneKey(t), `«${t}»: il bot e le pagine non lo leggono allo stesso modo`);
}

// Liste degli abbonati (dalla 3.45.0): «Abbonamento martedì», sabato, domenica o jolly, scritto o dal pulsante.
for (const [t, giorno] of [["Abbonamento martedì", "MARTEDI"], ["abbonamento martedi", "MARTEDI"], ["ABBONAMENTI DEL MARTEDI'", "MARTEDI"],
  ["abbonamento, sabato", "SABATO"], ["Abbonamento domenica", "DOMENICA"], ["/abbonamento jolly", "JOLLY"]]) {
  chiamate.length = 0;
  p = await rispondi({ chat: 42, testo: t }, db);
  assert.deepEqual(chiamate.find(([c]) => c === "abbonati"), ["abbonati", giorno], `«${t}»: lista sbagliata`);
  assert.ok(!chiamate.some(([c]) => c === "cerca"), `«${t}» cercato come nome`);
  assert.ok(!p.menu, `«${t}»: la lista non si cancella`);
}
// Dal 31/12/2026 una riga per socio, a colonne: tessera, gite fatte e disponibili a larghezza fissa, poi il nome. Chi ha finito le gite sta in fondo, in una parte sua; una gita sola al singolare; i nomi non diventano tag; i jolly
// con gite disponibili si contano sotto la lista di un giorno.
r = (await rispondi({ chat: 42, testo: "Abbonamento martedì" }, db)).testo;
assert.equal(r, "<b>Abbonamento martedì</b>: 3 abbonati\nTessera │ gite fatte │ disponibili\n\n"
  + "<code>1. 21 │ 2 │ 3</code>  <b>ROSSI MARIO</b>\n<code>2.  – │ 1 │ 1</code>  <b>VERDI &lt;b&gt;</b>\n\n"
  + "Gite finite:\n<code>3. 30 │ 5 │ 0</code>  <b>BIANCHI ANNA</b>\n\n"
  + "Più 1 jolly con gite disponibili, valido ogni giorno.");
// La lista dei jolly non si conta da sola.
r = (await rispondi({ chat: 42, testo: "Abbonamento jolly" }, db)).testo;
assert.match(r, /^<b>Abbonamento jolly<\/b>: 2 abbonati\nTessera │ gite fatte │ disponibili\n\n<code>1. 40 │ 0 │ 5<\/code>  <b>NERI LUCA<\/b>\n/);
// Le colonne restano allineate con numeri di lunghezza diversa.
r = (await rispondi({ chat: 42, testo: "Abbonamento jolly" }, { ...db, abbonati: async () => [
  { card_number: "7", last_name: "A", first_name: "B", trips_used: 0, trips_left: 10 }, { card_number: "329", last_name: "C", first_name: "D", trips_used: 3, trips_left: 2 }] })).testo;
assert.match(r, /<code>1.   7 │ 0 │ 10<\/code>  <b>A B<\/b>\n<code>2. 329 │ 3 │  2<\/code>  <b>C D<\/b>$/);
// Righe facili da distinguere: numerate di seguito, anche fra le gite finite, con una riga vuota ogni 5 soci.
r = (await rispondi({ chat: 42, testo: "Abbonamento jolly" }, { ...db, abbonati: async () => Array.from({ length: 12 }, (_, i) => (
  { card_number: "50", last_name: `S${i + 1}`, first_name: "", trips_used: 0, trips_left: i < 11 ? 5 : 0 })) })).testo;
assert.equal(r.replace(/<[^>]+>/g, "").split("\n").slice(3).map((x) => x.split(" 50 ")[0]).join("|"),
  " 1.| 2.| 3.| 4.| 5.|| 6.| 7.| 8.| 9.|10.||11.||Gite finite:|12.");

assert.doesNotMatch(r, /Più/);
// Nessun abbonato, e nessun jolly.
r = (await rispondi({ chat: 42, testo: "Abbonamento sabato" }, { ...db, abbonati: async () => [] })).testo;
assert.equal(r, "<b>Abbonamento sabato</b>: nessun abbonato");
// Senza il giorno lo chiede; una chat non abilitata non legge niente.
chiamate.length = 0;
assert.match((await rispondi({ chat: 42, testo: "abbonamento" }, db)).testo, /martedì, sabato, domenica o jolly/);
assert.match((await rispondi({ chat: 7, testo: "Abbonamento martedì" }, db)).testo, /non è abilitata/);
assert.ok(!chiamate.some(([c]) => c === "abbonati"), "abbonati letti senza giorno o da una chat non abilitata");
assert.match((await rispondi({ chat: 42, testo: "/aiuto" }, db)).testo, /Abbonamento martedì/, "l'aiuto non parla degli abbonati");

// Telegram rifiuta i messaggi oltre 4096 caratteri: un testo lungo si divide a fine riga, senza perdere righe.
assert.deepEqual(dividi("una riga"), ["una riga"]);
const tanti = Array.from({ length: 200 }, (_, i) => ({ card_number: String(i + 1), last_name: "COGNOME LUNGO", first_name: "NOME", trips_used: 2, trips_left: 3 }));
r = (await rispondi({ chat: 42, testo: "Abbonamento jolly" }, { ...db, abbonati: async () => tanti })).testo;
const parti = dividi(r);
assert.ok(parti.length > 1 && parti.every((x) => x.length <= 4096), `parti di ${parti.map((x) => x.length)} caratteri`);
assert.equal(parti.join("\n"), r, "dividendo la lista si perde qualcosa");
assert.equal(dividi(r.split("\n").slice(0, 3 + 38 + 7).join("\n")).length, 1, "38 abbonati non stanno in un messaggio");

console.log("bot telegram: logica a posto");
