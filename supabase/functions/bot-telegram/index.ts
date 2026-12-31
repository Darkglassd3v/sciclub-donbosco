// Bot Telegram dello Sci Club (dalla 3.15, 26/11/2026): Telegram manda qui ogni messaggio (webhook), la funzione
// risponde con i numeri di tessera liberi, il telefono di un socio o gli abbonati di un giorno. Cosa rispondere lo decide
// logica.js; qui solo Telegram e database.
//
// Sicurezza:
// - Telegram firma ogni chiamata con l'intestazione X-Telegram-Bot-Api-Secret-Token, uguale al segreto dato con
//   setWebhook (TELEGRAM_WEBHOOK_SECRET): senza, la chiamata non è di Telegram e si scarta.
// - La funzione legge il database con la service_role (SUPABASE_SERVICE_ROLE_KEY, messa da Supabase), ma solo per
//   le chat in telegram_users; le funzioni telegram_…() del database non le può chiamare nessun altro.
// - Ogni domanda resta in telegram_queries, anche quelle delle chat non abilitate.
//
// - Ogni messaggio, del bot e del volontario, si cancella da Telegram dopo 10 minuti (dalla 3.15.3; dal 31/12/2026 tutti
//   tranne il benvenuto, che porta i pulsanti): ognuno resta in telegram_replies e ogni
//   minuto un'attività pianificata del database (pg_cron) chiama questa funzione con l'intestazione
//   X-Pulizia-Bot uguale a TELEGRAM_CLEANUP_SECRET; la funzione cancella quelli scaduti.
//
// Pubblicazione: senza verifica del JWT (Telegram non ne manda), con i segreti TELEGRAM_BOT_TOKEN,
// TELEGRAM_WEBHOOK_SECRET e TELEGRAM_CLEANUP_SECRET; vedi docs/TELEGRAM.md.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { dividi, pulisci, rispondi } from "./logica.js";

const TOKEN = Deno.env.get("TELEGRAM_BOT_TOKEN") ?? "";
const SEGRETO = Deno.env.get("TELEGRAM_WEBHOOK_SECRET") ?? "";
const PULIZIA = Deno.env.get("TELEGRAM_CLEANUP_SECRET") ?? "";
const MINUTI = 10;   // dopo quanto si cancellano i messaggi

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const db = {
  abilitata: async (chat: number) => {
    const { data, error } = await sb.from("telegram_users").select("chat_id").eq("chat_id", chat).maybeSingle();
    if (error) throw error;
    return Boolean(data);
  },
  liberi: async (quanti: number) => {
    const { data, error } = await sb.rpc("telegram_free_cards", { how_many: quanti });
    if (error) throw error;
    return data as number[];
  },
  cerca: async (testo: string) => {
    const { data, error } = await sb.rpc("telegram_phone_search", { query: testo });
    if (error) throw error;
    return data;
  },
  abbonati: async (giorno: string) => {
    const { data, error } = await sb.rpc("telegram_passes", { day: giorno });
    if (error) throw error;
    return data;
  },
  abilitaDaTelefono: async (chat: number, telefono: string) => {
    const { data, error } = await sb.rpc("telegram_enable_by_phone", { chat, phone: telefono });
    if (error) throw error;
    return data as string | null;
  },
  registra: async (chat: number, testo: string, abilitata: boolean) => {
    // Il registro non deve fermare la risposta: un errore qui si scrive solo nel log della funzione.
    const { error } = await sb.from("telegram_queries").insert({ chat_id: chat, text: testo, allowed: abilitata });
    if (error) console.error("registro del bot non scritto:", error.message);
  },
  ricordaRisposta: async (chat: number, messaggio: number) => {
    const { error } = await sb.from("telegram_replies").insert({ chat_id: chat, message_id: messaggio });
    if (error) console.error("risposta da cancellare non ricordata:", error.message);
  },
  risposteScadute: async (minuti: number) => {
    const { data, error } = await sb.rpc("telegram_take_due_replies", { older_than_minutes: minuti });
    if (error) throw error;
    return data as { chat_id: number; message_id: number }[];
  },
};

const telegram = {
  cancella: async (chat: number, messaggio: number) => {
    const r = await fetch(`https://api.telegram.org/bot${TOKEN}/deleteMessage`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat_id: chat, message_id: messaggio }),
    });
    // Un 4xx non cambia riprovando (messaggio già tolto, più vecchio di 48 ore, bot bloccato), tranne 429: troppe richieste.
    if (!r.ok) throw Object.assign(new Error(`deleteMessage ${r.status}`), { definitivo: r.status < 500 && r.status !== 429 });
  },
};

// Con `chiediContatto` sotto il messaggio il pulsante che manda il numero di chi lo tocca; con `menu` (il benvenuto alla
// chat abilitata) i pulsanti sempre visibili, una lista per riga; senza, la tastiera resta com'è.
// Solo il messaggio con `menu` resta: Telegram toglie i pulsanti insieme al messaggio che li ha mostrati. Gli altri si
// ricordano per cancellarli dopo MINUTI minuti.
async function manda(chat: number, testo: string, chiediContatto = false, menu?: string[][]) {
  const tastiera = chiediContatto
    ? { keyboard: [[{ text: "Condividi il mio numero", request_contact: true }]], resize_keyboard: true, one_time_keyboard: true }
    : menu ? { keyboard: menu.map((riga) => riga.map((text) => ({ text }))), resize_keyboard: true, is_persistent: true }
    : undefined;
  for (const [n, text] of dividi(testo).entries()) {   // una lista lunga di abbonati diventa più messaggi
    const r = await fetch(`https://api.telegram.org/bot${TOKEN}/sendMessage`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat_id: chat, text, parse_mode: "HTML", disable_web_page_preview: true, reply_markup: tastiera }),
    });
    if (!r.ok) {
      console.error("risposta non mandata:", r.status, await r.text());
      if (n) throw new Error("lista mandata a metà");   // chi l'ha chiesta deve saperlo: risponde il catch di Deno.serve
      return;
    }
    const id = (await r.json())?.result?.message_id;
    if (!menu && typeof id === "number") await db.ricordaRisposta(chat, id);
  }
}

Deno.serve(async (richiesta) => {
  if (richiesta.method !== "POST") return new Response("Metodo non ammesso.", { status: 405 });
  // La pulizia delle risposte scadute, chiamata ogni minuto dal database.
  if (richiesta.headers.has("X-Pulizia-Bot")) {
    if (!PULIZIA || richiesta.headers.get("X-Pulizia-Bot") !== PULIZIA) return new Response("Non autorizzato.", { status: 401 });
    try {
      return Response.json(await pulisci(db, telegram, MINUTI));
    } catch (errore) {
      console.error("pulizia:", errore);
      return new Response("Errore della pulizia.", { status: 500 });
    }
  }
  if (!SEGRETO || richiesta.headers.get("X-Telegram-Bot-Api-Secret-Token") !== SEGRETO) {
    return new Response("Non autorizzato.", { status: 401 });
  }
  let update;
  try { update = await richiesta.json(); } catch { return new Response("ok"); }
  const messaggio = update?.message;
  const chat = messaggio?.chat?.id;
  if (typeof chat !== "number") return new Response("ok");
  // Anche i messaggi del volontario si cancellano dopo MINUTI minuti (dalla 3.15.9), dal 31/12/2026 anche foto, vocali e
  // adesivi: in una chat privata il bot può cancellare quelli che riceve.
  if (typeof messaggio.message_id === "number") await db.ricordaRisposta(chat, messaggio.message_id);
  // Risponde solo a testo e numeri condivisi.
  const contatto = messaggio?.contact
    ? { telefono: String(messaggio.contact.phone_number ?? ""), utente: messaggio.contact.user_id }
    : null;
  if (typeof messaggio.text !== "string" && !contatto) return new Response("ok");
  try {
    const r = await rispondi({ chat, privata: messaggio.chat?.type === "private", testo: messaggio.text,
      mittente: messaggio.from?.id, contatto }, db);
    await manda(chat, r.testo, r.chiediContatto, r.menu);
  } catch (errore) {
    console.error("bot:", errore);
    await manda(chat, "Errore del sito, riprova fra poco.");
  }
  // Sempre 200: con un errore Telegram ripeterebbe lo stesso messaggio più volte.
  return new Response("ok");
});
