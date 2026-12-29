// Logica del bot Telegram dello Sci Club (dalla 3.15, 26/11/2026), separata da index.ts perché si possa provare
// con node (test-logica.mjs) senza Telegram né database: `db` fa le letture, qui si decide cosa rispondere.
//   /start, /aiuto   i comandi
//   /liberi          i primi 3 numeri di tessera liberi
//   /telefono NOME   il telefono di un socio (cognome, o cognome e nome); scrivere solo il nome vale lo stesso
//   /telefono NUMERO di chi è un numero di telefono (dalla 3.30.0); scrivere solo il numero vale lo stesso
// Una chat non abilitata riceve il pulsante «Condividi il mio numero» (dal 26/11/2026): se il numero condiviso è
// di chi scrive ed è fra quelli abilitati (telegram_phones), la chat si abilita da sola. Altrimenti il bot dice solo
// il numero della chat, da dare all'amministratore.

// I pulsanti sempre visibili alla chat abilitata (dalla 3.15.8): toccarli manda al bot il loro testo.
export const MENU = ["Tessere libere", "Numero di telefono"];

const AIUTO = "Tocca un pulsante qui sotto:\n• «Tessere libere»: i primi numeri di tessera liberi\n• «Numero di telefono»: "
  + "il telefono di un socio, scrivendo poi cognome e nome, oppure di chi è un numero, scrivendo il numero\n"
  + "Oppure i comandi /liberi e /telefono COGNOME NOME (o /telefono NUMERO).";
const CHIEDI_NOME = "Scrivi il cognome del socio (e il nome, se serve), per esempio: rossi mario\n"
  + "Oppure scrivi un numero di telefono per sapere di chi è, per esempio: 333 123 4567";

/** Testo per il parse_mode HTML di Telegram: i nomi dei soci non diventano tag. */
export const esc = (t) => String(t ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

/**
 * Il telefono come Telegram lo rende toccabile per chiamare (dalla 3.15.4): formato internazionale senza spazi.
 * Senza prefisso è italiano (+39); con + o 00 davanti il prefisso resta quello scritto; troppo corto, com'è.
 */
export function telefonoDaChiamare(telefono) {
  const scritto = String(telefono ?? "").trim();
  const cifre = scritto.replace(/\D/g, "");
  if (scritto.startsWith("+")) return "+" + cifre;
  if (cifre.startsWith("00")) return "+" + cifre.slice(2);
  if (cifre.length === 12 && cifre.startsWith("39")) return "+" + cifre;
  if (cifre.length >= 6 && cifre.length <= 11) return "+39" + cifre;
  return scritto;
}

/**
 * Di chi è un numero (dalla 3.30.0): le cifre del telefono scritto, senza 00 e 39 davanti, come phoneKey() di
 * web/shared.js e telegram_phone_search() di schema.sql. "" se il testo non è un telefono: lettere, o meno di 6 cifre.
 */
export function chiaveTelefono(testo) {
  const scritto = String(testo ?? "").trim();
  if (!/^\+?[\d\s.\-/()]+$/.test(scritto)) return "";
  const cifre = scritto.replace(/\D/g, "").replace(/^00/, "");
  const chiave = /^39\d{9,10}$/.test(cifre) ? cifre.slice(2) : cifre;
  return chiave.length >= 6 ? chiave : "";
}

/**
 * Il telefono su una riga sua con la cornetta, da toccare per chiamare, e sotto il link che apre la chat WhatsApp
 * La chiamata e la chat hanno simboli distinti: il verde resta riservato allo stato di iscrizione.
 * wa.me vuole il prefisso internazionale senza + né 00. Un numero inutilizzabile resta com'è, senza link.
 */
function telefonoConWhatsApp(telefono) {
  const numero = telefonoDaChiamare(telefono);
  const whatsapp = /^\+\d{8,15}$/.test(numero) ? `\n<a href="https://wa.me/${numero.slice(1)}">💬 › APRI CHAT WHATSAPP</a>` : "";
  return `\n📞 › <b>${esc(numero)}</b>${whatsapp}`;
}

function rigaSocio(s) {
  const nome = `${esc(s.last_name)} ${esc(s.first_name)}`.trim();
  const intestazione = s.enrolled
    ? `🟢 <b>${nome}</b>` + (s.card_number ? `\n🎫 Tessera <b>${esc(s.card_number)}</b>` : "")
    : `🔴 <b>${nome}</b>\nNon iscritto quest'anno`;
  if (s.phone) return `${intestazione}${telefonoConWhatsApp(s.phone)}`;
  if (s.payer_phone) return `${intestazione}\nnessun telefono, paga ${esc(s.payer_name)}:${telefonoConWhatsApp(s.payer_phone)}`;
  return `${intestazione}\nnessun telefono`;
}

/**
 * La risposta a un messaggio ({ chat, privata, testo, mittente, contatto: { telefono, utente } }). `db`: { abilitata(chat),
 * abilitaDaTelefono(chat, telefono), liberi(quanti), cerca(testo), registra(chat, testo, abilitata) }.
 * Ritorna { testo } in HTML di Telegram, con `chiediContatto` quando va mostrato il pulsante del numero.
 */
export async function rispondi(messaggio, db) {
  // Solo chat private (dalla 3.16): in un gruppo ogni membro leggerebbe i telefoni dei soci.
  if (messaggio.privata === false) return { testo: "Il bot risponde solo in chat privata: scrivigli direttamente." };
  const { testo, abilitata, cancella } = await testoRisposta(messaggio, db);
  // Alla chat abilitata i pulsanti; a quella non abilitata il pulsante del numero (non dopo un numero già mandato).
  // `cancella` (dalla 3.15.9): dopo 10 minuti si cancellano le risposte con i telefoni dei soci e, dal 29/12/2026, coi
  // numeri di tessera liberi; le altre restano, e con loro i pulsanti (vedi manda() in index.ts).
  return { testo, ...(cancella ? { cancella } : {}),
    ...(abilitata ? { menu: MENU } : messaggio.contatto ? {} : { chiediContatto: true }) };
}

async function testoRisposta({ chat, testo, mittente, contatto }, db) {
  if (contatto) {
    // Telegram manda anche i contatti di altre persone: vale solo il numero di chi scrive.
    if (contatto.utente !== mittente) {
      await db.registra(chat, "(numero condiviso)", false);
      return { testo: "Condividi solo il tuo numero, col pulsante «Condividi il mio numero»." };
    }
    let chi = null;
    try {
      chi = await db.abilitaDaTelefono(chat, contatto.telefono);
    } finally {
      await db.registra(chat, "(numero condiviso)", Boolean(chi));   // anche se il database non risponde
    }
    return chi ? { testo: `Ciao ${esc(chi)}, ora puoi usare il bot.\n${AIUTO}`, abilitata: true }
      : { testo: `Il tuo numero non è fra quelli abilitati. Comunica all'amministratore dello Sci Club il numero della chat: ${chat}` };
  }
  const scritto = String(testo ?? "").trim();
  const ok = await db.abilitata(chat);
  await db.registra(chat, scritto.slice(0, 200), ok);
  if (!ok) {
    return { testo: "Questa chat non è abilitata. Tocca «Condividi il mio numero» qui sotto: se il tuo numero è fra quelli "
      + `abilitati dallo Sci Club, il bot si attiva. Oppure comunica all'amministratore il numero della chat: ${chat}` };
  }
  const r = await testoAbilitata(scritto, db);
  return { ...(typeof r === "string" ? { testo: r } : r), abilitata: true };
}

/** La risposta a una chat abilitata: i pulsanti valgono i comandi, un nome scritto è una ricerca. */
async function testoAbilitata(scritto, db) {
  if (scritto === MENU[1]) return CHIEDI_NOME;
  if (scritto === MENU[0]) scritto = "/liberi";

  const [comando, ...resto] = scritto.split(/\s+/);
  const nome = comando.startsWith("/") ? resto.join(" ") : scritto;
  const cmd = comando.toLowerCase().replace(/@.*$/, "");   // «/liberi@NomeBot» nei gruppi
  if (cmd === "/start" || cmd === "/aiuto" || cmd === "/help" || !scritto) return AIUTO;
  if (cmd === "/liberi") {
    const numeri = await db.liberi(3);
    // Si cancella: dopo un po' quei numeri possono essere già assegnati.
    return { testo: numeri.length ? `Primi numeri di tessera liberi: <b>${numeri.join(", ")}</b>` : "Nessun numero di tessera libero.",
      cancella: true };
  }
  if (cmd.startsWith("/") && cmd !== "/telefono") return `Comando sconosciuto.\n${AIUTO}`;
  const chiave = chiaveTelefono(nome);
  if (chiave) {
    const soci = await db.cerca(nome);
    // Un pezzo di numero (meno di 9 cifre) resta com'è: col +39 davanti sembrerebbe un numero intero, e sbagliato.
    const numero = `<b>${esc(chiave.length >= 9 ? telefonoDaChiamare(nome) : chiave)}</b>`;
    if (!soci.length) return `Nessun socio ha il numero ${numero}.`;
    return { testo: `Il numero ${numero} è di:\n` + soci.map(rigaSocio).join("\n\n")
      + (soci.length === 5 ? "\n\n(solo i primi 5: scrivi il numero intero per restringere)" : ""), cancella: true };
  }
  if (nome.replace(/[^\p{L}]/gu, "").length < 2) return "Scrivi almeno 2 lettere del cognome, per esempio: /telefono rossi";
  const soci = await db.cerca(nome);
  if (!soci.length) return `Nessun socio trovato per «${esc(nome)}».`;
  return { testo: soci.map(rigaSocio).join("\n\n") + (soci.length === 5 ? "\n\n(solo i primi 5: aggiungi il nome per restringere)" : ""),
    cancella: true };
}

/**
 * Cancella su Telegram le risposte del bot più vecchie di `minuti` (dalla 3.15.3): telefoni dei soci e tessere libere.
 * `db.risposteScadute(minuti)` le toglie dal database e le restituisce ({ chat_id, message_id }); `telegram.cancella`
 * le cancella una per una. Una che non si cancella (tolta a mano, più vecchia di 48 ore) non ferma le altre.
 */
export async function pulisci(db, telegram, minuti = 10) {
  let cancellate = 0, errori = 0;
  for (const r of await db.risposteScadute(minuti)) {
    try {
      await telegram.cancella(r.chat_id, r.message_id);
      cancellate++;
    } catch {
      errori++;
    }
  }
  return { cancellate, errori };
}
