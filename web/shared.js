// Utility condivise tra le tre pagine.
//
// Nella 1.x showToast() era copiata identica in tre file HTML e il calcolo del
// saldo esisteva in due varianti (calc() in gestione soci, renderRow() nel
// pannello pagamenti). Qui c'è una sola implementazione di ciascuna.

const { url: SUPABASE_URL, anonKey: SUPABASE_ANON_KEY } = window.SUPABASE_CONFIG;

// Un token appena rinnovato a volte è rifiutato per un attimo: «JWT issued at future» (l'API del
// database ha l'orologio un poco indietro rispetto al login di Supabase, che firma il token; 28/10/2026).
// Si riprova dopo un secondo, al massimo tre volte; ogni altra risposta torna com'è.
const FUTURE_TOKEN_RETRIES = 3;
async function fetchRetryingFutureToken(input, init) {
  for (let attempt = 0; ; attempt++) {
    const response = await fetch(input, init);
    if (response.status !== 401 || attempt === FUTURE_TOKEN_RETRIES) return response;
    const body = await response.clone().json().catch(() => null);
    if (!body || body.message !== "JWT issued at future") return response;
    await new Promise((ok) => setTimeout(ok, 1000));
  }
}

// Regola del sito (3/11/2026): ogni richiesta al database che dura più di 400 ms mostra la scritta
// «Caricamento…»; più breve non si vede, per non far lampeggiare la pagina. Dal 19/11/2026 (richiesta: «quando carica
// il sito non si capisce») è un velo su tutta la pagina, con la scritta al centro, che blocca clic e tasto Tab (inert)
// finché la richiesta non torna; poi il fuoco torna dov'era. Mentre si scrive in un campo (le ricerche mentre si digita)
// resta l'etichetta in alto, che non blocca: il velo coprirebbe il campo a ogni lettera.
let pendingRequests = 0, waitingTimer = null, hidingTimer = null, focusBeforeVeil = null;
const isTyping = () => Boolean(document.activeElement?.matches?.("textarea, [contenteditable], "
  + "input:not([type=button]):not([type=submit]):not([type=checkbox]):not([type=radio]):not([type=file]):not([type=range])"));
function showWaiting(active) {
  let label = document.getElementById("caricamento");
  if (!label && !active) return;
  if (!label) {
    label = document.createElement("div");
    label.id = "caricamento";
    label.setAttribute("role", "status");
    label.textContent = "Caricamento…";
    document.body.append(label);
  }
  const wasVeil = label.classList.contains("velo");
  const veil = active && (wasVeil || !isTyping());
  if (veil && !wasVeil) {
    focusBeforeVeil = document.activeElement;
    for (const x of document.body.children) if (x !== label) x.inert = true;
  } else if (!veil && wasVeil) {
    for (const x of document.body.children) x.inert = false;
    if (focusBeforeVeil?.isConnected && focusBeforeVeil !== document.body) focusBeforeVeil.focus({ preventScroll: true });
    focusBeforeVeil = null;
  }
  label.classList.toggle("velo", veil);
  label.hidden = !active;
  // Nello strato in cima del browser, come le finestre di dialogo: una finestra aperta (es. «Nuovo utente») starebbe
  // sopra il velo, bloccata e senza «Caricamento…». Aperto dopo la finestra, il velo le sta sopra.
  if (label.showPopover) {
    label.popover = "manual";
    if (active && !label.matches(":popover-open")) label.showPopover();
    if (!active && label.matches(":popover-open")) label.hidePopover();
  }
}
// Una richiesta senza risposta (rete caduta, hotspot lento) non resta appesa con «Caricamento…»: dopo
// questo tempo si interrompe da sola e la pagina mostra l'errore di connessione (errorMessage()).
let requestTimeoutMs = 20000;
async function fetchWithWaiting(input, init) {
  pendingRequests++;
  clearTimeout(hidingTimer);
  hidingTimer = null;
  waitingTimer ??= setTimeout(() => showWaiting(true), 400);
  // Non per i file (ricevute del bilancio): un caricamento lento ma vivo non va interrotto. E non nei
  // browser senza AbortSignal.timeout/any (prima del 2024): lì le richieste restano senza tempo massimo.
  const isFile = String(input?.url || input).includes("/storage/v1/");
  let signal = init?.signal;
  if (!isFile && AbortSignal.timeout && (!signal || AbortSignal.any)) {
    const limit = AbortSignal.timeout(requestTimeoutMs);
    signal = signal ? AbortSignal.any([signal, limit]) : limit;
  }
  try {
    return await fetchRetryingFutureToken(input, signal ? { ...init, signal } : init);
  } finally {
    if (--pendingRequests === 0) {
      clearTimeout(waitingTimer);
      waitingTimer = null;
      // Un attimo prima di togliere la scritta: fra due richieste di fila il velo resta, non sparisce e ricompare.
      hidingTimer = setTimeout(() => { hidingTimer = null; if (!pendingRequests) showWaiting(false); }, 150);
    }
  }
}

const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { global: { fetch: fetchWithWaiting } });

// ---------------------------------------------------------------------------
// Autenticazione e permessi
//
// Dalla 2.5 i ruoli non sono più una scala: ognuno ha un elenco di permessi
// (soci, pagamenti, riepilogo, storico, bilancio, gite, polizze, social,
// gestione), scritto una volta sola nel database (role_permissions() in
// supabase/schema.sql; dalla 2.6 lo sceglie il superadmin in Gestione > Ruoli)
// e letto da qui con my_access(). Le pagine chiedono un permesso, non un ruolo.
// ---------------------------------------------------------------------------

/**
 * Dove arriva chi entra, in ordine: la prima pagina che il suo ruolo può
 * aprire. È così che un link solo, la radice del sito, va bene per tutti.
 * Il sito di ricerca sta in /ricerca/, accanto alle pagine del gestionale.
 */
const LANDING_PAGES = [
  ["soci", "index.html"],
  ["elenco", "elenco.html"],
  ["pagamenti", "admin.html"],
  ["riepilogo", "riepilogo.html"],
  ["bilancio", "bilancio.html"],
  ["polizze", "assicurazione.html"],
  ["social", "social.html"],
  ["cerca", "ricerca/index.html"],
  ["gite", "ricerca/gite.html"],
  ["stampe", "stampe.html"],
];

/**
 * Il superadmin che guarda il sito come un altro ruolo torna sé stesso: da fare
 * prima di ogni uscita (anche quella del login per un ruolo senza pagine), se
 * no la vista resta salvata nel database e vale al prossimo accesso.
 */
async function closeViewAs(access) {
  if (access && access.real_role === "superadmin" && access.role !== "superadmin") {
    await sb.rpc("set_view_as", { role: null });
  }
}

/** Blocca la pagina se non c'è una sessione valida. Da chiamare per prima. */
async function requireAuth() {
  const { data } = await sb.auth.getSession();
  if (!data.session) {
    const returnTo = encodeURIComponent(location.pathname.split("/").pop() || "index.html");
    location.replace(`login.html?next=${returnTo}`);
    return null;
  }
  return data.session;
}

/**
 * Uscire chiude anche il "Vedi come" del superadmin: la vista sta nel
 * database e varrebbe anche al prossimo accesso, su qualunque dispositivo,
 * magari da una pagina senza la fascia per tornare. Si esce e si rientra
 * sé stessi.
 */
async function logout() {
  await closeViewAs(await getProfile().catch(() => null));
  rememberAccess(null);
  await sb.auth.signOut();
  location.replace("login.html");
}

let _accessCache = null;
let _accessReading = null;   // la lettura in corso: chi chiede nel frattempo aspetta quella

/**
 * Chi è collegato: { email, role, real_role, permissions, change_password, first_name, last_name }.
 * `role` è il ruolo con cui si sta guardando il sito ("vedi come" del
 * superadmin), `real_role` quello vero; `change_password` è true finché la
 * password iniziale non è stata cambiata. null senza sessione o senza ruolo.
 * Cache in memoria per pagina.
 */
async function getProfile() {
  if (_accessCache) return _accessCache;
  return _accessReading ??= readAccess().finally(() => { _accessReading = null; });
}

async function readAccess() {
  const { data: { session } } = await sb.auth.getSession();
  if (!session) { rememberAccess(null); return null; }
  const { data, error } = await sb.rpc("my_access");
  if (error) throw error;
  _accessCache = (data && data[0]) || null;
  rememberAccess(_accessCache);
  return _accessCache;
}

/**
 * Ruolo e permessi per la barra della prossima pagina: lo script nell'head
 * li scrive su <html> prima del primo disegno (vedi brand.css), così le voci
 * non compaiono a scatti. Stanno in localStorage per valere anche in una
 * scheda nuova. null li dimentica (logout, niente sessione).
 * Name (userName(), in `email`) and role name too: the head script shows them in the user box (brand.css,
 * --chi and --ruolo) before my_access answers.
 */
function rememberAccess(access) {
  try {
    if (access) localStorage.setItem("sciclub-ruolo", JSON.stringify(
      { role: access.role, permissions: access.permissions,
        email: userName(access), roleName: ROLE_NAMES[access.role] || access.role }));
    else localStorage.removeItem("sciclub-ruolo");
  } catch (e) { /* storage negato: la barra si aggiorna come prima */ }
  const html = document.documentElement;
  if (access) {
    html.dataset.ruolo = access.role;
    html.dataset.permessi = access.permissions.join(" ");
  } else {
    delete html.dataset.ruolo;
    delete html.dataset.permessi;
    delete html.dataset.chi;
  }
}

/** true se chi è collegato ha il permesso. */
async function can(permission) {
  const access = await getProfile();
  return !!access && access.permissions.includes(permission);
}

/** La pagina di arrivo di chi è collegato, o null se non può aprire niente. */
function landingPage(access) {
  const item = access && LANDING_PAGES.find(([permission]) => access.permissions.includes(permission));
  return item ? item[1] : null;
}

/**
 * Da chiamare per prima in ogni pagina: senza sessione manda al login, senza
 * il permesso manda alla pagina di arrivo del proprio ruolo (chi ha un link
 * vecchio o sbagliato finisce dove può lavorare, invece che davanti a una
 * pagina vuota). Chi non ha nessun ruolo torna al login, che glielo spiega.
 * Chi ha ancora la password iniziale va a cambiarla, prima di tutto il resto.
 * Restituisce la sessione, o null se la pagina se ne sta andando.
 */
async function requirePermission(permission) {
  const currentSession = await requireAuth();
  if (!currentSession) return null;
  let access;
  try {
    access = await getProfile();
  } catch (error) {
    // Rete o database giù: nessuna pagina prende l'errore, e restava «Caricamento…» senza dire niente.
    setLoading(false);
    showToast(`Impossibile leggere i permessi di accesso (${errorMessage(error)}). Ricaricare la pagina tra qualche istante.`, "is-danger");
    return null;
  }
  if (access && access.change_password) {
    location.replace("password.html");
    return null;
  }
  // Uno o più permessi: basta averne uno (es. l'Elenco soci, per soci o riepilogo).
  if (access && [].concat(permission).some((p) => access.permissions.includes(p))) return currentSession;
  const landing = landingPage(access);
  location.replace(landing || "login.html?senza=1");
  return null;
}

const EYE_OPEN = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/></svg>';
const EYE_CLOSED = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
  + '<path d="M17.94 17.94A10.07 10.07 0 0 1 12 20c-7 0-11-8-11-8a18.45 18.45 0 0 1 5.06-5.94M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 8 11 8a18.5 18.5 0 0 1-2.16 3.19m-6.72-1.07a3 3 0 1 1-4.24-4.24"/>'
  + '<line x1="1" y1="1" x2="23" y2="23"/></svg>';

/**
 * L'occhio dentro i campi password (login e cambio password, .campo-password
 * in brand.css): data-mostra è l'id del campo. Chi vede poco scrive alla
 * cieca e sbaglia.
 */
function bindShowPassword() {
  document.querySelectorAll("[data-mostra]").forEach((button) => {
    const field = document.getElementById(button.dataset.mostra);
    const draw = () => {
      const visible = field.type === "text";
      button.innerHTML = visible ? EYE_CLOSED : EYE_OPEN;
      button.setAttribute("aria-label", visible ? "Nascondi la password" : "Mostra la password");
      button.title = button.getAttribute("aria-label");
      button.setAttribute("aria-pressed", String(visible));
    };
    button.addEventListener("click", () => {
      field.type = field.type === "password" ? "text" : "password";
      draw();
    });
    draw();
  });
}

/**
 * Chi può scegliere una tessera riservata (prices.min_role): la stessa regola
 * di card_allowed() nel database. 'utente' = tutti, 'admin' = admin e
 * superadmin, 'superadmin' = solo superadmin.
 */
function allowedCard(minRole, roleKey) {
  return !minRole || minRole === "utente" || roleKey === "superadmin" || roleKey === minRole;
}

// ---------------------------------------------------------------------------
// Notifiche
// ---------------------------------------------------------------------------

/**
 * Mostra un messaggio temporaneo. Crea da sé il contenitore se la pagina non
 * ce l'ha, così ogni pagina può chiamarla senza markup dedicato.
 *
 * Sta sotto la barra e non sopra: comparendo in cima copriva i pulsanti di
 * navigazione proprio mentre si stava cercando di premerli.
 *
 * Un errore resta finché non lo si chiude: dopo quattro secondi spariva prima
 * che chi legge piano arrivasse in fondo, e il socio restava non salvato
 * senza che nessuno se ne accorgesse. Le conferme se ne vanno da sole.
 */
const LIST_UNAVAILABLE = "Elenco non disponibile: ricaricare la pagina.";

/** Dopo un errore gli elenchi ancora in attesa lo dicono, invece di restare per sempre su «Caricamento…». */
function listsUnavailable() {
  for (const x of document.querySelectorAll("body *")) {
    if (!x.children.length && x.id !== "caricamento" && x.textContent.trim() === "Caricamento…") x.textContent = LIST_UNAVAILABLE;
  }
}

function showToast(message, typeName = "is-success") {
  let toast = document.getElementById("statusToast");
  if (!toast) {
    toast = document.createElement("div");
    toast.id = "statusToast";
    document.body.appendChild(toast);
  }
  const err = typeName === "is-danger";
  if (err) listsUnavailable();
  toast.textContent = message;
  toast.className = `notification ${typeName}`;
  toast.setAttribute("role", err ? "alert" : "status");
  toast.style.cssText =
    "display:block;position:fixed;top:calc(var(--barra-h, 68px) + 12px);left:50%;" +
    "transform:translateX(-50%);z-index:90;width:max-content;max-width:min(92vw,520px);text-align:center;" +
    "box-shadow:0 4px 12px rgba(0,0,0,.2);";
  clearTimeout(showToast._timer);
  if (err) {
    const doClose = document.createElement("button");
    doClose.type = "button";
    doClose.className = "button is-light is-fullwidth mt-3";
    doClose.textContent = "Chiudi";
    doClose.addEventListener("click", () => (toast.style.display = "none"));
    toast.appendChild(doClose);
    return;
  }
  showToast._timer = setTimeout(() => {
    toast.style.display = "none";
  }, 8000);
}

// ---------------------------------------------------------------------------
// Campi con un errore: bordo rosso e la pagina che scorre fin lì
//
// Vale per tutto il sito. Un campo che il browser non accetta quando si prova
// a salvare (required, min, step...: l'evento "invalid") e un campo che una
// pagina segnala con markError() prendono il bordo rosso finché non li si
// cambia; la pagina scorre al primo e il fuoco ci va. Prima l'errore era solo
// un messaggio in alto, e il campo non si trovava.
// ---------------------------------------------------------------------------

/** Dove si vede il bordo: il campo, o per una scelta (radio, spunta) il suo gruppo. */
function fieldBorder(field) {
  const choice = field.matches?.("input[type=radio], input[type=checkbox]");
  return (choice && field.closest("fieldset, [role=radiogroup]")) || field;
}

/** Il nome del campo come lo legge chi compila: la sua etichetta, senza l'asterisco. */
function fieldName(field) {
  const border = fieldBorder(field);
  const text = border.matches("fieldset") ? border.querySelector("legend")?.textContent
    : (field.id && document.querySelector(`label[for="${CSS.escape(field.id)}"]`)?.textContent)
      || field.getAttribute("aria-label") || field.placeholder;
  return (text || "").replace(/\*/g, "").replace(/\s+/g, " ").trim();
}

/** Bordo rosso sul campo (o sul suo gruppo) finché non lo si cambia; aria-invalid per chi usa il lettore di schermo. */
function markField(field) {
  const border = fieldBorder(field);
  border.classList.add("campo-errore");
  field.setAttribute("aria-invalid", "true");
  const removeOne = () => { border.classList.remove("campo-errore"); field.removeAttribute("aria-invalid"); };
  border.addEventListener("input", removeOne, { once: true });
  border.addEventListener("change", removeOne, { once: true });
}

// I campi segnati nello stesso momento (un Salva ne trova più d'uno): si va al
// primo e, se la pagina non ha già spiegato l'errore, un messaggio li nomina tutti.
let fieldsToShow = [];
function goToFields(fields, alreadySaid = false) {
  if (!fieldsToShow.length) {
    setTimeout(() => {
      const [first] = fieldsToShow;
      const names = [...new Set(fieldsToShow.map(fieldName).filter(Boolean))];
      fieldsToShow = [];
      fieldBorder(first).scrollIntoView({ block: "center" });
      first.focus({ preventScroll: true });
      if (!goToFields.giaDetto) showToast(`Da completare o correggere: ${names.join(", ")}.`, "is-danger");
      goToFields.giaDetto = false;
    });
  }
  fieldsToShow.push(...fields);
  if (alreadySaid) goToFields.giaDetto = true;
}

/**
 * Un errore su un campo, trovato dalla pagina: bordo rosso, la pagina scorre fin
 * lì e il messaggio lo spiega. `campo` può essere anche il gruppo (fieldset): il
 * fuoco va sulla sua prima scelta.
 */
function markError(field, message) {
  const focusTarget = field.matches("fieldset") ? field.querySelector("input, select, textarea") || field : field;
  markField(focusTarget);
  showToast(message, "is-danger");
  goToFields([focusTarget], true);
}

// Quello che il browser non accetta: required vuoto, numero fuori da min/step...
document.addEventListener("invalid", (theEvent) => {
  markField(theEvent.target);
  goToFields([theEvent.target]);
}, true);

/**
 * Pulsante A+ della barra: tre grandezze del testo (17, 19, 21px), poi si
 * torna alla normale. La scelta resta in questo browser; lo script nell'head
 * di ogni pagina la rimette prima del primo disegno, così il testo non
 * salta da piccolo a grande a ogni cambio di pagina.
 */
function toggleTextSize() {
  const html = document.documentElement;
  const level = (Number(html.dataset.testo || 0) + 1) % 3;
  if (level) html.dataset.testo = level;
  else delete html.dataset.testo;
  try { localStorage.setItem("sciclub-testo", level); } catch (e) {}
}

/**
 * Segnala che si sta caricando con il filo dentro la barra.
 *
 * Prima calava un velo bianco su tutta la pagina: ad ogni salvataggio lo
 * schermo sbiancava e poi tornava, e il contenuto sembrava ricaricarsi da
 * capo. Il filo dice la stessa cosa senza far sparire niente.
 */
function setLoading(active) {
  const thread = document.getElementById("avanzamento");
  if (thread) thread.classList.toggle("attiva", !!active);
}

/**
 * Segna la voce della pagina aperta nel menu e ne scrive il nome nella barra
 * del telefono. Ogni pagina ha già nel suo HTML la voce segnata e il gruppo
 * aperto (il menu non si muove al caricamento); qui si segue anche la sezione
 * di Social scritta nell'indirizzo (#post, #grafiche, #impostazioni).
 */
(function markCurrentPage() {
  const mark = () => {
    const items = [...document.querySelectorAll(".barra-voci a[href]")];
    if (!items.length) return;
    const current = location.pathname.split("/").pop() || "index.html";
    const item = items.find((a) => a.getAttribute("href") === current + location.hash)
      || items.find((a) => a.getAttribute("href").split("#")[0] === current)
      || document.querySelector('.barra-voci a[aria-current="page"]');   // un nome di file diverso: vale quella dell'HTML
    if (!item) return;
    items.forEach((a) => { if (a !== item) a.removeAttribute("aria-current"); });
    item.setAttribute("aria-current", "page");
    if (item.closest("details")) item.closest("details").open = true;
    const nome = item.cloneNode(true);
    nome.querySelectorAll(".conta").forEach((x) => x.remove());
    document.querySelectorAll(".barra-pagina").forEach((x) => { x.textContent = nome.textContent.trim(); });
  };
  document.addEventListener("DOMContentLoaded", mark);
  window.addEventListener("hashchange", mark);
})();

/**
 * Il menu sul telefono è un pannello: «Menu» lo apre e lo chiude, come Esc,
 * una voce scelta e un tocco fuori. Aperto, il fuoco va alla prima voce;
 * chiuso, torna al pulsante.
 */
function openMenu(isOpen) {
  const button = document.querySelector(".apri-menu");
  if (!button) return;
  document.documentElement.classList.toggle("menu-aperto", isOpen);
  button.setAttribute("aria-expanded", String(isOpen));
  if (isOpen) document.querySelector(".barra-voci a:not([hidden]), .barra-voci summary")?.focus();
  else button.focus();
}
document.addEventListener("DOMContentLoaded", () => {
  const button = document.querySelector(".apri-menu");
  if (!button) return;
  const isOpen = () => document.documentElement.classList.contains("menu-aperto");
  button.addEventListener("click", () => openMenu(!isOpen()));
  document.addEventListener("keydown", (e) => { if (e.key === "Escape" && isOpen()) openMenu(false); });
  document.addEventListener("click", (e) => {
    if (isOpen() && (!e.target.closest(".barra-voci, .apri-menu") || e.target.closest(".barra-voci a"))) openMenu(false);
  });
  markTheme();
});

/** Tema chiaro o scuro, ricordato nel browser: lo script nell'head lo rimette prima del primo disegno. */
function toggleTheme() {
  const html = document.documentElement;
  const dark = html.dataset.tema !== "scuro";
  if (dark) html.dataset.tema = "scuro";
  else delete html.dataset.tema;
  try { localStorage.setItem("sciclub-tema", dark ? "scuro" : ""); } catch (e) { /* storage negato: vale fino alla prossima pagina */ }
  markTheme();
}

function markTheme() {
  const dark = document.documentElement.dataset.tema === "scuro";
  document.querySelectorAll(".voce-tema").forEach((b) => b.setAttribute("aria-pressed", String(dark)));
}

/** Chi è collegato, come lo mostra la barra: nome e cognome (dalla 3.47.1), o l'email finché mancano nel profilo. */
const userName = (access) => [access.first_name, access.last_name].filter(Boolean).join(" ") || access.email || "";

/** Chi è entrato, in alto a destra (e in fondo al menu sul telefono): nome e ruolo con cui si guarda il sito. */
function writeUser(access) {
  document.querySelectorAll(".barra-utente").forEach((x) => {
    x.innerHTML = access
      ? `<span class="chi">${esc(userName(access))}</span><span class="ruolo">${esc(ROLE_NAMES[access.role] || access.role)}</span>`
      : "";
  });
}

/** Il nostro sci club nei messaggi ai soci e nel profilo; chi è di un club affiliato ha il suo. */
const OUR_CLUB = "Sci Club Don Bosco Asti";

/** Nome, cognome e sci club di chi è collegato (club null: il nostro); li scrive in «Profilo personale». */
async function myProfile() {
  const { data: { session } } = await sb.auth.getSession();
  const { data, error } = await sb.from("profiles").select("first_name, last_name, club:affiliated_clubs(id, name)")
    .eq("user_id", session.user.id).maybeSingle();
  if (error) throw error;
  return data || {};
}

/**
 * «Profilo personale», dalla matita accanto al nome: nome, cognome e sci club, che firmano i messaggi ai soci. Salvato, avvisa la pagina con l'evento
 * «profilo» (i Pagamenti riscrivono i solleciti). Un errore sta nella finestra: l'avviso della pagina le resterebbe sotto.
 */
async function openMyProfile() {
  openMenu(false);   // sul telefono il menu si chiude: alla fine il fuoco torna sul pulsante «Menu»
  let me, clubs;
  setLoading(true);
  try {
    const [profile, list] = await Promise.all([myProfile(), sb.from("affiliated_clubs").select("id, name").order("name")]);
    if (list.error) throw list.error;
    [me, clubs] = [profile, list.data];
  } catch (error) {
    showToast("Impossibile leggere il profilo: " + errorMessage(error), "is-danger");
    return;
  } finally {
    setLoading(false);
  }
  const dialog = document.createElement("dialog");
  dialog.id = "dlgProfilo";
  dialog.className = "finestra";
  dialog.setAttribute("aria-labelledby", "titoloProfilo");
  dialog.innerHTML = `<form><h2 id="titoloProfilo">Profilo personale</h2>
    <p class="mb-4">Nome e sci club firmano i messaggi ai soci, come il sollecito WhatsApp.</p>
    <div class="field"><label class="label" for="profiloNome">Nome</label>
      <input class="input" id="profiloNome" autocomplete="given-name" maxlength="60" required value="${esc(me.first_name || "")}"></div>
    <div class="field"><label class="label" for="profiloCognome">Cognome</label>
      <input class="input" id="profiloCognome" autocomplete="family-name" maxlength="60" required value="${esc(me.last_name || "")}"></div>
    <div class="field"><label class="label" for="profiloClub">Sci club</label>
      <div class="select is-fullwidth"><select id="profiloClub"><option value="">${OUR_CLUB}</option>${
        clubs.map((c) => `<option value="${c.id}"${c.id === me.club?.id ? " selected" : ""}>${esc(c.name)}</option>`).join("")}</select></div></div>
    <p class="has-text-danger has-text-weight-bold" role="alert"></p>
    <div class="buttons"><button type="button" class="button is-medium" data-annulla>Annulla</button>
      <button type="submit" class="button is-medium is-link">Salva</button></div></form>`;
  dialog.querySelector("[data-annulla]").addEventListener("click", () => dialog.close());
  dialog.addEventListener("close", () => dialog.remove());
  dialog.querySelector("form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const submit = dialog.querySelector('[type="submit"]');
    submit.disabled = true;
    const name = { first_name: el("profiloNome").value.trim(), last_name: el("profiloCognome").value.trim() };
    const { error } = await sb.rpc("set_my_profile", { ...name, club_id: Number(el("profiloClub").value) || null });
    submit.disabled = false;
    dialog.querySelector('[role="alert"]').textContent = error ? "Profilo non salvato: " + errorMessage(error) : "";
    if (error) return;
    dialog.close();
    showToast("Profilo salvato.");
    if (_accessCache) {
      rememberAccess(Object.assign(_accessCache, name));
      writeUser(_accessCache);
    }
    window.dispatchEvent(new Event("profilo"));
  });
  document.body.append(dialog);
  dialog.showModal();
}

/**
 * Le voci con data-permesso nascono nascoste nel markup e compaiono solo a
 * chi ha quel permesso: partendo nascoste non lampeggiano davanti a chi non
 * deve vederle mentre i permessi si caricano. È solo la barra: ogni pagina
 * controlla il permesso da sé (requirePermesso), e il database le policy.
 */
document.addEventListener("DOMContentLoaded", async () => {
  const items = document.querySelectorAll(".barra-voci [data-permesso]");
  if (!items.length) return;
  writeMenuLabels();
  const access = await getProfile().catch(() => null);
  for (const item of items) {
    item.hidden = !(access && access.permissions.includes(item.dataset.permesso));
  }
  writeUser(access);
  barHeight();
  showViewAs(access);
  if (access) menuLabels().catch(() => {});
});

/**
 * L'altezza vera della barra in --barra-h: sul computer la barra va su due
 * righe quando le voci non ci stanno (brand.css), e le strisce delle sezioni,
 * gli avvisi e la testa dei post si attaccano sotto di lei, non sotto
 * un'altezza fissa. Cambia solo con le voci, coi loro nomi e con la finestra
 * (anche lo zoom): si ricalcola lì. La stessa in ricerca/comune.js.
 */
function barHeight() {
  const bar = document.querySelector(".barra");
  if (bar) document.documentElement.style.setProperty("--barra-h", `${bar.offsetHeight}px`);
}
window.addEventListener("resize", barHeight);

/**
 * I nomi delle voci della barra scelti in Gestione > Ruoli (tabella
 * nav_labels), per chiave di permesso: { cerca: "Ricerca", ... }. Una voce
 * senza nome tiene quello scritto nella pagina. Si ricordano nel browser, così
 * la pagina dopo li scrive subito invece di mostrare per un attimo quelli di
 * sempre. Gli stessi in ricerca/comune.js (i due siti non condividono file).
 */
let MENU_LABELS = (() => {
  try { return JSON.parse(localStorage.getItem("sciclub-voci")) || {}; } catch (e) { return {}; }
})();

/** Scrive i nomi nella barra; il nome di sempre resta in data-nome per tornarci. */
function writeMenuLabels() {
  document.querySelectorAll(".barra-voci [data-permesso]").forEach((item) => {
    // Il nome sta nello span accanto all'icona (nel gruppo, dentro summary).
    const text = item.querySelector(":scope > span, :scope > summary > span") || item;
    if (item.dataset.nome === undefined) item.dataset.nome = text.textContent;
    text.textContent = MENU_LABELS[item.dataset.permesso] || item.dataset.nome;
  });
  barHeight();
}

/** Rilegge i nomi dal database, li ricorda e li scrive nella barra. */
async function menuLabels() {
  const { data, error } = await sb.from("nav_labels").select("key, label");
  if (error) throw error;
  MENU_LABELS = Object.fromEntries(data.map((r) => [r.key, r.label]));
  try { localStorage.setItem("sciclub-voci", JSON.stringify(MENU_LABELS)); } catch (e) { /* storage negato */ }
  writeMenuLabels();
  return MENU_LABELS;
}

/**
 * "Vedi come": mentre il superadmin guarda il sito come un altro ruolo, una
 * fascia gialla fissa in fondo allo schermo lo dice su ogni pagina, con il
 * pulsante per tornare sé stesso. Senza, dopo un po' ci si dimenticherebbe
 * di averlo acceso e si crederebbe il sito guasto.
 */
function showViewAs(access) {
  if (!access || access.real_role !== "superadmin" || access.role === "superadmin") return;
  const band = document.createElement("div");
  band.className = "fascia-vedi-come";
  band.setAttribute("role", "status");
  band.innerHTML = `Visualizzazione come <b>${esc(ROLE_NAMES[access.role] || access.role)}</b>
    <button type="button" class="button is-dark">Torna alla vista superadmin</button>`;
  band.querySelector("button").addEventListener("click", () => viewAs(null));
  document.body.append(band);
}

/** Guarda il sito come `ruolo` (null per tornare superadmin) e riparte dalla sua pagina. */
async function viewAs(roleKey) {
  const { error } = await sb.rpc("set_view_as", { role: roleKey });
  if (error) { showToast("Impossibile cambiare vista: " + errorMessage(error), "is-danger"); return; }
  _accessCache = null;
  const access = await getProfile();
  location.href = roleKey ? landingPage(access) || "index.html" : "gestione.html";
}

/** Come si chiamano i ruoli a schermo. */
const ROLE_NAMES = {
  superadmin: "Superadmin",
  admin: "Admin",
  tesoriere: "Tesoriere",
  assicurazione: "Assicurazione",
  gite: "Utente (ricerca e gite)",
  social: "Social",
};

/**
 * Avviso sotto un campo codice fiscale, a partire dall'esito di taxCodeOutcome()
 * (qui sotto): solo «Codice fiscale errato» (o, a campo vuoto, «Codice
 * proposto») e il codice proposto, che è un pulsante: il click lo scrive nel
 * campo. Il motivo non si dice: chi compila vuole il codice giusto, non la
 * regola. `esito.messaggio`, se c'è, prende il posto della frase. Non blocca
 * niente: chi ha il documento davanti decide. `dopo` viene chiamata quando il
 * codice proposto finisce nel campo.
 */
function showTaxCodeNotice(box, field, outcome, after) {
  if (!outcome || outcome.ok) {
    box.hidden = true;
    box.replaceChildren();
    return;
  }
  const row = document.createElement("p");
  row.textContent = outcome.messaggio || (field.value.trim()
    ? `Codice fiscale errato${outcome.suggerito ? ", codice proposto:" : "."}` : "Codice proposto:");
  box.replaceChildren(row);
  if (outcome.suggerito) {
    const usa = document.createElement("button");
    usa.type = "button";
    usa.className = "button is-link is-small";
    usa.setAttribute("aria-label", `Usa il codice proposto ${outcome.suggerito}`);
    usa.innerHTML = `<code>${esc(outcome.suggerito)}</code>`;
    usa.addEventListener("click", () => {
      field.value = outcome.suggerito;
      box.hidden = true;
      box.replaceChildren();
      if (after) after();
    });
    box.append(usa);
  }
  box.hidden = false;
}

// Codice fiscale e comuni: librerie @marketto (codice-fiscale-utils e belfiore-connector-embedded,
// in web/vendor/, versioni in librerie.toml), caricate dalle pagine che le usano. L'elenco dei
// comuni e degli stati esteri sa quando sono esistiti: per un nato nel 1957 a Lu il comune è LU,
// non Lu e Cuccaro Monferrato (2019).

/** Il codice fiscale come si salva: maiuscolo, senza spazi né altri segni. */
const cleanTaxCode = (value) => String(value ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");

// Se un file delle librerie non si è caricato, codice fiscale e città restano senza controlli e
// suggerimenti, ma la scheda si compila e si salva lo stesso.
const taxCodeLibrariesLoaded = () => typeof CodiceFiscaleUtils === "object" && typeof BelfioreConnector === "object";
const taxCodeLibrary = () => (taxCodeLibrary.utils ??= new CodiceFiscaleUtils.CodiceFiscaleUtils(BelfioreConnector.belfioreConnector));

/** I comuni e gli stati esteri esistiti alla data di nascita (tutti, senza data). */
const placesAt = (dataNascita) => (dataNascita ? BelfioreConnector.belfioreConnector.active(dataNascita) : BelfioreConnector.belfioreConnector);

/**
 * Il luogo scritto nella scheda nell'elenco della libreria, esistito alla data se c'è, o null:
 * prima nella provincia scritta, poi ovunque. Con la provincia si riprova togliendo le ultime parole del nome: l'elenco
 * ha solo i nomi ufficiali, e «LU MONFERRATO» (AL) è il comune di LU.
 */
async function findPlace(luogo, provincia, dataNascita) {
  if (!taxCodeLibrariesLoaded()) return null;
  const words = String(luogo || "").trim().split(/\s+/).filter(Boolean);
  if (!words.length) return null;
  const places = placesAt(dataNascita);
  const inProvince = provincia?.trim() ? places.byProvince(provincia.trim().toUpperCase()) : null;
  const tries = [[inProvince, words], [places, words]];
  if (inProvince) for (let i = words.length - 1; i > 0; i--) tries.push([inProvince, words.slice(0, i)]);
  for (const [source, name] of tries) {
    const found = source && await source.findByName(name.join(" ")).catch(() => null);
    if (found) return found;
  }
  return null;
}

/**
 * I luoghi che contengono il testo scritto, esistiti alla data `date` se c'è (solo i comuni con
 * `onlyCities`): prima il nome uguale, poi quelli che cominciano così, poi gli altri; a parità,
 * quelli della provincia scritta. Al massimo `limit`, come { name, province } in maiuscolo
 * (province vuota per gli stati esteri).
 */
async function searchPlaces(text, { date, provincia, onlyCities = false, limit = 15 } = {}) {
  if (!taxCodeLibrariesLoaded()) return [];
  const query = String(text || "").trim().toUpperCase();
  if (query.length < 2) return [];
  const source = onlyCities ? placesAt(date).cities : placesAt(date);
  const found = (await source.searchByName(query).catch(() => null)) || [];
  const province = String(provincia || "").trim().toUpperCase();
  const rank = (p) => (p.name.toUpperCase() === query ? 0 : p.name.toUpperCase().startsWith(query) ? 2 : 4) + (p.province === province ? 0 : 1);
  return found.sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name, "it")).slice(0, limit)
    .map((p) => ({ name: p.name.toUpperCase(), province: p.province || "" }));
}

/**
 * Il codice fiscale calcolato dai dati della scheda (cognome, nome, dataNascita AAAA-MM-GG,
 * sesso M/F, luogo, provincia), o null se manca un dato o il luogo non è nell'elenco.
 */
async function computeTaxCode({ cognome, nome, dataNascita, sesso, luogo, provincia } = {}) {
  if (!taxCodeLibrariesLoaded()) return null;
  if (!cognome?.trim() || !nome?.trim() || !dataNascita || !/^[MF]$/.test(sesso || "")) return null;
  const place = await findPlace(luogo, provincia, dataNascita);
  return place && taxCodeLibrary().parser.encodeCf({ lastName: cognome.trim(), firstName: nome.trim(), date: dataNascita, gender: sesso, place });
}

/**
 * Il codice fiscale scritto confrontato con la scheda, per showTaxCodeNotice(): null se il campo
 * è vuoto o tutto torna.
 *   - Codice non valido: «Codice fiscale errato» e, se i dati bastano, il codice calcolato.
 *   - Codice valido che non torna con la scheda: si dice che cosa non torna e che cosa dice il
 *     codice, senza proporne un altro. Un codice valido è quasi sempre copiato giusto dalla tessera
 *     sanitaria ed è la scheda ad avere un dato sbagliato: il 6/11 una data sbagliata faceva proporre
 *     un codice sbagliato al posto di quello giusto.
 * Si confronta solo quello che la scheda ha; il luogo solo se è nell'elenco.
 */
async function taxCodeOutcome(written, details = {}) {
  if (!taxCodeLibrariesLoaded()) return null;
  const code = cleanTaxCode(written);
  if (!code) return null;
  const check = taxCodeLibrary().validator.codiceFiscale(code);
  if (!(await check.valid)) return { ok: false, suggerito: await computeTaxCode(details) };
  const { cognome, nome, dataNascita, sesso, luogo, provincia } = details;
  const differences = [];
  if (cognome?.trim() && nome?.trim() && (check.mismatchLastName(cognome.trim()) || check.mismatchFirstName(nome.trim()))) differences.push("cognome o nome");
  if (dataNascita && check.mismatchBirthDate(dataNascita)) differences.push("data di nascita");
  if (/^[MF]$/.test(sesso || "") && check.mismatchGender(sesso)) differences.push("sesso");
  const place = await findPlace(luogo, provincia, dataNascita);
  if (place && await check.mismatchBirthPlace(place)) differences.push("luogo di nascita");
  if (!differences.length) return null;
  const { date, gender, place: codePlace } = await taxCodeLibrary().parser.cfDecode(code);
  const day = date ? `${String(date.getUTCDate()).padStart(2, "0")}/${String(date.getUTCMonth() + 1).padStart(2, "0")}/${date.getUTCFullYear()}` : "";
  const where = codePlace ? ` a ${codePlace.name.toUpperCase()}${codePlace.province ? ` (${codePlace.province})` : ""}` : "";
  return { ok: false, messaggio: `Il codice fiscale non corrisponde alla scheda (${differences.join(", ")}): è di `
    + `${gender === "F" ? "una donna nata" : "un uomo nato"} il ${day}${where}. Controllare la scheda o la tessera sanitaria.` };
}

// ---------------------------------------------------------------------------
// Excel dei tesserati della stagione (Riepilogo)
//
// L'elenco completo, per chi ha il permesso riepilogo: il ruolo assicurazione
// non lo può scaricare. Le liste per l'assicurazione, con il loro tracciato,
// le fa la pagina Assicurazione (excelList()).
// ---------------------------------------------------------------------------

/** "2026-01-31" → "31/01/2026". */
function dataIt(iso) {
  if (!iso) return "";
  const [a, m, g] = String(iso).slice(0, 10).split("-");
  return `${g}/${m}/${a}`;
}

/**
 * Carica una libreria dal CDN la prima volta che serve, una volta sola anche
 * con due clic di fila. `cosa` finisce nel messaggio d'errore ("per l'Excel").
 * Se il caricamento fallisce si può riprovare.
 */
const _scriptLoading = {};
function loadScript(src, what, integrity) {
  _scriptLoading[src] ??= new Promise((ok, ko) => {
    const script = document.createElement("script");
    script.src = src;
    // Con l'impronta il browser rifiuta un file cambiato sul CDN.
    if (integrity) { script.integrity = integrity; script.crossOrigin = "anonymous"; }
    script.onload = ok;
    script.onerror = () => {
      delete _scriptLoading[src];
      script.remove();
      ko(new Error(`impossibile scaricare il modulo ${what}: verificare la connessione e riprovare.`));
    };
    document.head.append(script);
  });
  return _scriptLoading[src];
}

// SheetJS si carica solo al primo clic, e serve due volte a stagione. Usata
// solo per SCRIVERE: i suoi problemi noti riguardano la lettura di file
// altrui. Se un giorno si leggerà il file restituito dall'assicurazione,
// passare alla versione di cdn.sheetjs.com.
// Dal 16/10/2026 è xlsx-js-style 1.2.0: la stessa SheetJS 0.18.5 (stessa
// API, XLSX) che in più scrive gli stili delle celle, grassetto e corpo del
// carattere; la versione Community non li scrive. Fissata con l'impronta.
function loadXlsx() {
  if (window.XLSX) return Promise.resolve();
  return loadScript("https://cdn.jsdelivr.net/npm/xlsx-js-style@1.2.0/dist/xlsx.bundle.js", "per l'Excel",
    "sha384-OUW9euuUyxyHcAhTqbhI+Iyb8LMssXt/cpz0yXhs9UWG2/R/uaWdakx/4cfww7Vb");
}

/**
 * Scarica un Excel da stampare: in orizzontale e largo una pagina. SheetJS
 * scrive solo i margini, non l'impostazione di stampa: la si aggiunge nel
 * file già scritto (un xlsx è uno zip; XLSX.CFB lo apre). Con i caratteri
 * grandi sei colonne non stanno più in un A4 in verticale, e la data di
 * nascita e il telefono finivano su un secondo foglio di carta.
 */
function downloadPrintableExcel(book, file) {
  for (const nome of book.SheetNames) {
    book.Sheets[nome]["!margins"] = { left: 0.4, right: 0.4, top: 0.5, bottom: 0.5, header: 0.3, footer: 0.3 };
  }
  const zip = XLSX.CFB.read(new Uint8Array(XLSX.write(book, { type: "array", bookType: "xlsx" })), { type: "array" });
  zip.FileIndex.forEach((item, i) => {
    if (!/\/xl\/worksheets\/sheet\d+\.xml$/.test(zip.FullPaths[i])) return;
    const xml = new TextDecoder().decode(item.content)
      // sheetPr va per primo dentro worksheet, pageSetup subito dopo pageMargins (ordine dello standard).
      .replace(/(<worksheet[^>]*>)/, '$1<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>')
      .replace(/(<pageMargins[^>]*\/>)/, '$1<pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>');
    item.content = new TextEncoder().encode(xml);
    item.size = item.content.length;
  });
  const records = XLSX.CFB.write(zip, { fileType: "zip", type: "array" });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(new Blob([records], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }));
  link.download = file;
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(link.href), 10000);
}

/** "1980-01-31" → data di Excel (a mezzanotte, ora locale, come la legge SheetJS); vuoto se manca. */
function dataExcel(iso) {
  if (!iso) return "";
  const [a, m, g] = String(iso).slice(0, 10).split("-").map(Number);
  return new Date(a, m - 1, g);
}

/**
 * Scelta delle colonne (Elenco soci e, dalla 3.39, Fogli pullman): una riga per colonna in `list`, con la casella e i
 * pulsanti «Su» e «Giù». Prima quelle in `ticked`, nel loro ordine, poi le altre di `columns` ([[chiave, nome], …]);
 * quelle in `locked` non si possono togliere.
 */
function fillColumnPicker(list, columns, ticked, locked = []) {
  const path = { su: '<path d="m6 15 6-6 6 6"/>', giu: '<path d="m6 9 6 6 6-6"/>' };
  const arrow = (dir, key, label) => `<button type="button" class="button is-light" data-colonna="${key}" data-sposta="${dir}" `
    + `aria-label="Sposta ${esc(label)} più ${dir === "su" ? "su" : "giù"}"><svg class="icona" viewBox="0 0 24 24" fill="none" `
    + `stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${path[dir]}</svg>`
    + `<span>${dir === "su" ? "Su" : "Giù"}</span></button>`;
  const order = [...ticked.map((key) => columns.find(([k]) => k === key)), ...columns.filter(([key]) => !ticked.includes(key))];
  list.innerHTML = order.map(([key, label]) => `<li><label class="checkbox"><input type="checkbox" value="${key}"`
    + `${ticked.includes(key) ? " checked" : ""}${locked.includes(key) ? " disabled" : ""}> ${esc(label)}</label>`
    + `${arrow("su", key, label)}${arrow("giu", key, label)}</li>`).join("");
  markColumnEnds(list);
}

/** Il primo non sale e l'ultimo non scende. */
function markColumnEnds(list) {
  [...list.children].forEach((li, i, items) => {
    li.querySelector('[data-sposta="su"]').disabled = i === 0;
    li.querySelector('[data-sposta="giu"]').disabled = i === items.length - 1;
  });
}

/**
 * «Su» e «Giù» spostano la colonna di un posto; il lettore di schermo sente in `live` dove è finita (`first`: il
 * numero della prima, `what`: come si chiama) e il fuoco resta sul pulsante, o passa all'altro se questo arriva in cima o in fondo.
 */
function moveColumn(event, live, first = 1, what = "la colonna") {
  const button = event.target.closest("[data-sposta]");
  if (!button || button.disabled) return;
  const item = button.closest("li"), list = item.parentElement;
  const up = button.dataset.sposta === "su";
  const other = up ? item.previousElementSibling : item.nextElementSibling;
  if (!other) return;
  if (up) other.before(item); else other.after(item);
  markColumnEnds(list);
  const items = [...list.children];
  live.textContent = `${item.querySelector("label").textContent.trim()} ora è ${what} ${items.indexOf(item) + first} di ${items.length + first - 1}.`;
  (button.disabled ? item.querySelector(`[data-sposta="${up ? "giu" : "su"}"]`) : button).focus();
}

/** Lunghezza a schermo di una cella: una data vale "31/12/2026", non il numero di serie di Excel. */
const cellLength = (v) => (v instanceof Date ? 10 : String(v ?? "").length);

/**
 * Le larghezze delle colonne (!cols), dalla cella più lunga di ognuna: prima
 * erano fisse e i cognomi o i luoghi lunghi restavano tagliati. Le righe
 * prima di `intestazione` (il titolo delle Stampe) non contano: vanno su
 * tutta la larghezza. `fattore` allarga per un corpo più grande dell'11,
 * `fattoreTesta` per l'intestazione (in grassetto e più grande dei dati).
 */
function columnWidths(rows, heading = 0, factor = 1, headFactor = factor) {
  const [headerEl = [], ...records] = rows.slice(heading);
  const columns = Math.max(0, headerEl.length, ...records.map((r) => r.length));
  return Array.from({ length: columns }, (_, c) => {
    const wide = Math.max(cellLength(headerEl[c]) * headFactor, ...records.map((r) => cellLength(r[c]) * factor));
    return { wch: Math.min(50, Math.max(8, Math.ceil(wide) + 3)) };
  });
}

/**
 * Un foglio di Excel leggibile anche da chi ci vede poco: colonne larghe
 * quanto il testo, dati in corpo 14 (prima 12), intestazione delle colonne in
 * grassetto 15 bianco sul blu del club, così non si confonde coi dati. Le
 * righe prima di `intestazione` sono titoli: grassetto 18, unite su tutte le
 * colonne. `sezioni` ([[riga, livello], …]): le righe che fanno da titolo a un gruppo di soci (i corsi nelle
 * Stampe), unite e su fondo chiaro, sempre più chiaro e rientrato scendendo di livello. `aCapo`: i testi più lunghi della colonna (50 al massimo) vanno a capo in una riga più alta.
 * `opzioni` passa ad aoa_to_sheet (dateNF).
 */
function readableSheet(rows, { intestazione: heading = 0, gruppi: groups = null, sezioni: sectionList = [], aCapo: wrap = false, ...options } = {}) {
  const sheet = XLSX.utils.aoa_to_sheet(rows, options);
  const sections = new Map(sectionList);
  const cols = columnWidths(rows.filter((_, r) => !sections.has(r)), heading, 1.3, 1.5);
  sheet["!cols"] = cols;
  const font = { name: "Calibri", sz: 14 };
  const styles = {
    titolo: { font: { ...font, sz: 18, bold: true, color: { rgb: "084C8D" } }, alignment: { vertical: "center" } },
    testa: { font: { ...font, sz: 15, bold: true, color: { rgb: "FFFFFF" } }, fill: { patternType: "solid", fgColor: { rgb: "084C8D" } },
      alignment: { vertical: "center" } },
    // A sinistra anche date e numeri: a destra una data toccava la colonna dopo.
    dati: { font, alignment: { vertical: "center", horizontal: "left" } },
  };
  const sectionStyle = (depth) => ({ font: { ...font, sz: depth ? 14 : 15, bold: true, color: { rgb: "084C8D" } },
    fill: { patternType: "solid", fgColor: { rgb: tint("084C8D", Math.min(.95, .75 + .12 * depth)) } },
    alignment: { vertical: "center", horizontal: "left", ...(depth ? { indent: depth } : {}) } });
  // In una colonna larga 50 stanno circa 36 caratteri in corpo 14.
  const lines = (v) => Math.ceil(cellLength(v) / 36);
  for (const [addressText, cell] of Object.entries(sheet)) {
    if (addressText[0] === "!") continue;
    const { r } = XLSX.utils.decode_cell(addressText);
    const stile = sections.has(r) ? sectionStyle(sections.get(r)) : styles[r < heading ? "titolo" : r === heading ? "testa" : "dati"];
    // Il formato delle date (dateNF) va dentro lo stile, se no lo stile lo cancella.
    cell.s = cell.z ? { ...stile, numFmt: cell.z } : stile;
    if (wrap && r > heading && !sections.has(r) && lines(cell.v) > 1) cell.s = { ...cell.s, alignment: { ...cell.s.alignment, wrapText: true } };
  }
  // Altezze delle righe per il corpo più grande: Excel non le rifà da solo.
  sheet["!rows"] = rows.map((row, r) => ({ hpt: r < heading ? 30 : r === heading ? 26
    : wrap && !sections.has(r) ? 22 * Math.max(1, ...row.map(lines)) : 22 }));
  if (groups) {
    // Gruppi di colonne (`gruppi`: [{ nome, colore, colonne }], nella riga subito sopra i nomi delle
    // colonne): ognuno col suo colore, unito sulle sue colonne; i nomi delle colonne nello stesso
    // colore su fondo chiaro. Le righe prima, se ci sono, sono titoli su tutta la larghezza.
    const g = heading - 1;
    let c = 0;
    sheet["!merges"] = [...Array.from({ length: g }, (_, r) => ({ s: { r, c: 0 }, e: { r, c: Math.max(0, cols.length - 1) } })),
      ...groups.flatMap(({ colore, colonne }) => {
      for (let k = c; k < c + colonne; k++) {
        const top = sheet[XLSX.utils.encode_cell({ r: g, c: k })], under = sheet[XLSX.utils.encode_cell({ r: g + 1, c: k })];
        if (top) top.s = { ...styles.testa, fill: { patternType: "solid", fgColor: { rgb: colore } }, alignment: { vertical: "center", horizontal: "center" } };
        if (under) under.s = { ...styles.testa, font: { ...styles.testa.font, color: { rgb: colore } }, fill: { patternType: "solid", fgColor: { rgb: tint(colore) } } };
      }
      const merge = colonne > 1 ? [{ s: { r: g, c }, e: { r: g, c: c + colonne - 1 } }] : [];
      c += colonne;
      return merge;
    })];
  } else if (heading > 0) {
    sheet["!merges"] = Array.from({ length: heading }, (_, r) => ({ s: { r, c: 0 }, e: { r, c: Math.max(0, cols.length - 1) } }));
  }
  if (sections.size) sheet["!merges"] = [...(sheet["!merges"] || []), ...[...sections.keys()].map((r) => ({ s: { r, c: 0 }, e: { r, c: Math.max(0, cols.length - 1) } }))];
  return sheet;
}

/** "084C8D" schiarito verso il bianco (k 0–1): il fondo dei nomi delle colonne di un gruppo. */
const tint = (rgb, k = .85) => rgb.match(/../g)
  .map((h) => { const v = parseInt(h, 16); return Math.round(v + (255 - v) * k).toString(16).padStart(2, "0"); }).join("").toUpperCase();

/**
 * Il foglio (xml di xl/worksheets/sheetN.xml) con le prime `rows` righe e `cols` colonne bloccate:
 * restano in vista mentre si scorre. xlsx-js-style scrive solo <sheetView workbookViewId="0"/>,
 * senza blocco: lo si aggiunge qui.
 */
function frozenPaneXml(xml, rows, cols) {
  const pane = rows && cols ? "bottomRight" : rows ? "bottomLeft" : "topRight";
  const split = `${cols ? ` xSplit="${cols}"` : ""}${rows ? ` ySplit="${rows}"` : ""}`;
  return xml.replace(/<sheetView ([^>]*?)\/>/, `<sheetView $1><pane${split} topLeftCell="${XLSX.utils.encode_cell({ r: rows, c: cols })}" `
    + `activePane="${pane}" state="frozen"/><selection pane="${pane}"/></sheetView>`);
}

/** Scarica il libro Excel; `blocca` ({ righe, colonne }) le tiene ferme in ogni foglio mentre si scorre. */
function saveBook(book, fileName, { righe: rows = 0, colonne: cols = 0 } = {}) {
  const zip = rows || cols ? XLSX.CFB.read(new Uint8Array(XLSX.write(book, { bookType: "xlsx", type: "array" })), { type: "array" }) : null;
  const entries = zip ? zip.FullPaths.filter((p) => /xl\/worksheets\/sheet\d+\.xml$/.test(p)).map((p) => XLSX.CFB.find(zip, p)).filter(Boolean) : [];
  // Niente blocco chiesto, o nessun foglio nel file: lo si scarica com'è.
  if (!entries.length) { XLSX.writeFile(book, fileName); return; }
  for (const entry of entries) {
    entry.content = new TextEncoder().encode(frozenPaneXml(new TextDecoder().decode(entry.content), rows, cols));
    entry.size = entry.content.length;
  }
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([XLSX.CFB.write(zip, { fileType: "zip", type: "array" })],
    { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }));
  a.download = fileName;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
}

// jsPDF per la scheda del socio, anche lui solo al primo clic.
function loadPdf() {
  if (window.jspdf) return Promise.resolve();
  return loadScript("https://cdn.jsdelivr.net/npm/jspdf@2.5.1/dist/jspdf.umd.min.js", "per il PDF",
    "sha384-JcnsjUPPylna1s1fvi1u12X5qjY5OL56iySh75FdtrwhO/SWXgMjoVqcKyIIWOLk");
}

/**
 * Scarica un foglio Excel dei soci passati. `columns`: [[intestazione, (socio) => valore, formato], ...]; il
 * formato, se c'è, è quello di Excel per i numeri della colonna (dalla 3.29: gli importi in euro dei Pagamenti).
 * `titolo` va nella prima riga, su tutta la larghezza; `gruppi` ([{ nome, colore, colonne }]) mette
 * sopra i nomi delle colonne la riga dei gruppi colorati (readableSheet()); `blocca` ({ righe,
 * colonne }) le tiene ferme mentre si scorre (saveBook()); `foglio` è il nome del foglio; `altri` aggiunge
 * fogli con le stesse colonne ([{ foglio, righe, titolo }]); `avviso` ((n) => testo) cambia il messaggio finale
 * quando le righe non sono soci (per esempio gli indirizzi del file per VOXmail).
 */
async function downloadExcel(rows, nome, columns, { gruppi: groups = null, blocca: freeze = {}, titolo: title = null, foglio: sheetName = "Soci",
  altri: others = [], avviso: notice = null } = {}) {
  if (!rows.length) { showToast("Nessun socio da scaricare."); return; }
  await loadXlsx();
  const sheetOf = (people, sheetTitle) => {
    const top = [...(sheetTitle ? [[sheetTitle]] : []), ...(groups ? [groups.flatMap((g) => [g.nome, ...Array(g.colonne - 1).fill("")])] : [])];
    const table = [columns.map(([titleText]) => titleText), ...people.map((s) => columns.map(([, theValue]) => theValue(s) ?? ""))];
    const sheet = readableSheet([...top, ...table], { intestazione: top.length, gruppi: groups });
    columns.forEach(([, , numFmt], c) => {
      if (!numFmt) return;
      for (let r = top.length + 1; r < top.length + table.length; r++) {
        const cell = sheet[XLSX.utils.encode_cell({ r, c })];
        if (cell) { cell.z = numFmt; cell.s = { ...cell.s, numFmt }; }
      }
      // La colonna era misurata sul numero (120), ma si legge il testo formattato («a credito € 1.234,00»):
      // stretta, Excel mostrerebbe «####». Stessa misura di columnWidths() per i dati (corpo 14, fattore 1,3).
      const longest = Math.max(0, ...people.map((s) => {
        const v = columns[c][1](s);
        return (typeof v === "number" ? XLSX.SSF.format(numFmt, v) : String(v ?? "")).length;
      }));
      sheet["!cols"][c] = { wch: Math.max(sheet["!cols"][c]?.wch || 0, Math.min(50, Math.ceil(longest * 1.3) + 3)) };
    });
    return sheet;
  };
  const book = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(book, sheetOf(rows, title), sheetName);
  // `altri` ([{ foglio, righe, titolo }], dal 26/11/2026): fogli in più con le stesse colonne, per esempio uno per sci club.
  for (const other of others) XLSX.utils.book_append_sheet(book, sheetOf(other.righe, other.titolo), other.foglio.slice(0, 31));
  saveBook(book, `${nome}-${new Date().toISOString().slice(0, 10)}.xlsx`, freeze);
  showToast(notice ? notice(rows.length) : rows.length === 1 ? "Scaricato 1 socio." : `Scaricati ${rows.length} soci.`);
}

/**
 * Tutte le righe di una lettura, a pagine di 1000: Supabase non ne dà di più
 * per chiamata, e un elenco tagliato in silenzio (la stagione 2025 aveva 677
 * soci, non lontano) arriverebbe all'assicurazione senza che nessuno se ne
 * accorga. `crea` rifà la stessa richiesta, che deve avere un ordine stabile.
 */
async function allRows(create) {
  const PAGE = 1000;
  const rows = [];
  for (let da = 0; ; da += PAGE) {
    const { data, error } = await create().range(da, da + PAGE - 1);
    if (error) throw error;
    rows.push(...data);
    if (data.length < PAGE) return rows;
  }
}

/**
 * L'etichetta colorata di un giorno di gita (SABATO, DOMENICA, MARTEDI, JOLLY),
 * o stringa vuota. Colori in brand.css, "Giorni delle gite"; è la stessa di
 * dayLabel() in ricerca/comune.js.
 */
const DAY_NAMES = { SABATO: "Sabato", DOMENICA: "Domenica", MARTEDI: "Martedì", JOLLY: "Jolly" };
function dayLabel(dayKey) {
  return DAY_NAMES[dayKey] ? `<span class="giorno-etichetta" data-giorno="${dayKey}">${DAY_NAMES[dayKey]}</span>` : "";
}

/**
 * Cognome o nome con le sole lettere A-Z, senza accenti, spazi e apostrofi:
 * "D'Angelo" → "DANGELO". È norm_name() di schema.sql, che riempie la colonna
 * members.name_key ("DANGELO MARIO"): ricerca e doppioni confrontano quella,
 * così la stessa persona scritta in due modi si trova.
 */
function nameKey(t) {
  return String(t ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase().replace(/[^A-Z]/g, "");
}

/**
 * Il numero di telefono scritto in una ricerca (dalla 3.30.0): le cifre senza 00 e senza 39 davanti, come
 * telegram_phone_key() di schema.sql, così «+39 333 123 4567» e «0039 3331234567» sono «3331234567». "" se il testo
 * non è un telefono: lettere, o meno di 6 cifre (un numero di tessera). Uguale a phoneKey() in ricerca/comune.js.
 */
function phoneKey(text) {
  const written = String(text ?? "").trim();
  if (!/^\+?[\d\s.\-/()]+$/.test(written)) return "";
  const digits = written.replace(/\D/g, "").replace(/^00/, "");
  const key = /^39\d{9,10}$/.test(digits) ? digits.slice(2) : digits;
  return key.length >= 6 ? key : "";
}

/**
 * Il filtro .or() di chi ha quel numero, da phoneKey(), anche solo un pezzo. Un numero estero si trova anche col prefisso;
 * il +39 non si guarda: «393331» è di chi ha 393 331…, non di tutti i +39 333 1…. Uguale in ricerca/comune.js.
 */
const phoneFilter = (key) => `phone.ilike.*${key}*,and(phone_prefix.neq."+39",phone_full.ilike.*${key}*)`;

/** Testo scritto dagli utenti, pronto per innerHTML. */
const esc = (t) => String(t ?? "").replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

/**
 * Domanda di conferma in una finestra sopra tutta la pagina, al posto di
 * confirm(). Un browser che ha bloccato le finestre di conferma della pagina
 * fa rispondere a confirm() "no" da solo, senza mostrare niente. Prima la
 * domanda prendeva il posto dei pulsanti che l'avevano aperta: in fondo alla
 * pagina o in una riga di tabella si notava poco, e non si capiva che la
 * pagina stava aspettando una risposta. Ora copre lo schermo, e finché non si
 * risponde non si tocca altro. Annulla è già scelto: un Invio distratto non
 * fa niente. `dove` è il riquadro dei pulsanti che l'ha aperta: alla chiusura
 * il cursore torna lì. `pericolo: false` per le domande che non tolgono
 * niente (salvare, incassare): il "Sì" è blu invece che rosso. `elenco`:
 * testi da mostrare uno per punto sotto la domanda, quando in una frase sola
 * non si leggerebbero. `scelta` ({ etichetta, opzioni: [[valore, testo]], manca }): una scelta obbligatoria
 * fra pulsanti tondi, nessuno già scelto; senza scelta il "Sì" mostra `manca` e non chiude; la scelta arriva
 * ad alSi (dalla 3.34.0: come ha pagato il nucleo, in Pagamenti).
 * Stile in brand.css (dialog.finestra.finestra-domanda).
 */
function ask(dove, question, si, alSi, { pericolo: danger = true, dettagli: details = null, elenco: points = null, scelta: choice = null } = {}) {
  document.getElementById("finestraDomanda")?.remove();
  const dialog = document.createElement("dialog");
  dialog.id = "finestraDomanda";
  dialog.className = "finestra finestra-domanda";
  dialog.setAttribute("aria-labelledby", "finestraDomandaTesto");
  dialog.innerHTML = `<p class="domanda" id="finestraDomandaTesto">${esc(question)}</p>
    ${details ? dataTable(details) : ""}
    ${points?.length ? `<ul class="elenco-domanda">${points.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` : ""}
    ${choice ? `<fieldset class="scelta-domanda"><legend>${esc(choice.etichetta)}</legend>
      <div class="opzioni">${choice.opzioni.map(([value, label]) => `<label><input type="radio" name="sceltaDomanda"
        value="${esc(value)}"><span>${esc(label)}</span></label>`).join("")}</div>
      <p class="manca" data-manca role="alert" hidden>${esc(choice.manca)}</p></fieldset>` : ""}
    <div class="buttons">
      <button type="button" class="button is-medium" data-no>Annulla</button>
      <button type="button" class="button is-medium ${danger ? "is-danger" : "is-link"}" data-si>${esc(si)}</button>
    </div>`;
  const doClose = () => {
    dialog.close();
    dialog.remove();
    dove?.querySelector("button:not([hidden]):not([disabled])")?.focus();
  };
  dialog.querySelector("[data-si]").addEventListener("click", () => {
    const chosen = dialog.querySelector('input[name="sceltaDomanda"]:checked')?.value;
    // Con una scelta da fare, il "Sì" senza scelta non chiude: lo dice e porta sulla prima opzione.
    if (choice && !chosen) {
      dialog.querySelector("[data-manca]").hidden = false;
      dialog.querySelector('input[name="sceltaDomanda"]').focus();
      return;
    }
    doClose();
    alSi(chosen);
  });
  dialog.querySelector("[data-no]").addEventListener("click", doClose);
  // Esc vale come Annulla.
  dialog.addEventListener("cancel", (e) => { e.preventDefault(); doClose(); });
  document.body.append(dialog);
  dialog.showModal();
  dialog.querySelector("[data-no]").focus();
}

/**
 * Una piccola tabella per le finestre: un dato per riga, l'etichetta a
 * sinistra e il valore grande in grassetto. [[etichetta, valore], ...]; un
 * valore vuoto si scrive "non scritto" in rosso, così si nota. Prima i dati
 * stavano in una frase sola ("Salvare ROSSI MARIO? Codice fiscale …, nascita
 * …") e non si leggevano.
 */
function dataTable(rows) {
  return `<table class="tabella-dati"><tbody>${rows.map(([label, theValue]) => `<tr><th scope="row">${esc(label)}</th>
    <td${theValue ? "" : ' class="manca"'}>${theValue ? esc(theValue) : "non scritto"}</td></tr>`).join("")}</tbody></table>`;
}

// ---------------------------------------------------------------------------
// Importi
// ---------------------------------------------------------------------------

const num = (v) => parseFloat(v) || 0;

/** Come ha pagato il socio (members.payment_method, dalla 3.34.0): valore del database e testo da mostrare. */
const MESSAGGIO_METODO_OBBLIGATORIO = "Scegliere come ha pagato: contanti, bonifico, POS o Satispay.";
const PAYMENT_METHODS = { contanti: "Contanti", bonifico: "Bonifico", pos: "POS", satispay: "Satispay" };

/**
 * Formatta un importo in euro con il separatore delle migliaia: "€ 51.230,00"
 * è leggibile a colpo d'occhio, "€ 51230,00" richiede di contare le cifre.
 */
function fmt(v) {
  return "€ " + num(v).toLocaleString("it-IT", {
    // In italiano il punto delle migliaia manca sotto i 10.000 (5000,00 ma
    // 11.000,00): "always" lo mette sempre, così gli importi si confrontano.
    useGrouping: "always",
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
}

/**
 * Saldo di un socio. Il database lo espone già come colonna generata: questa
 * funzione serve per l'anteprima nel form, prima che la riga venga salvata.
 */
function balanceOf(member) {
  return num(member.total) - num(member.paid);
}

/** Totale, acconto e saldo di un capofamiglia più i suoi familiari a carico. */
function householdTotals(householdHead, familyMembers = []) {
  const rows = [householdHead, ...familyMembers].filter(Boolean);
  const totalAmount = rows.reduce((s, r) => s + num(r.total), 0);
  const deposit = rows.reduce((s, r) => s + num(r.paid), 0);
  return { totale: totalAmount, acconto: deposit, saldo: totalAmount - deposit };
}

// ---------------------------------------------------------------------------
// Dati
// ---------------------------------------------------------------------------

/**
 * Listino raggruppato per categoria: { TESSERA: [...], FAMIGLIA: [...] }, nell'ordine del
 * modulo di carta (position). Il prezzo è quello che paga il socio: per le tessere comprende
 * l'assicurazione (card_price() nel database). Anche le voci spente (active false): un socio
 * che le ha già le tiene, e il suo totale non cambia; nuove non si scelgono.
 */
async function loadPrices() {
  const { data, error } = await sb
    .from("prices")
    .select("category, name, price:card_price, min_role, trips, day, insurance, people, active, course_only")
    .order("category")
    .order("position", { nullsFirst: false })
    .order("card_price")
    .order("name");
  if (error) throw error;

  const byCategory = { TESSERA: [], FAMIGLIA: [], ABBONAMENTO: [], PRESCIISTICA: [], CORSO: [] };
  data.forEach((p) => {
    if (byCategory[p.category]) byCategory[p.category].push(p);
  });
  return byCategory;
}

/** Luoghi di partenza: { SABATO: [...], DOMENICA: [...] } */
async function loadDepartures() {
  const { data, error } = await sb
    .from("departures")
    .select("day, place")
    .eq("active", true)
    .order("place");
  if (error) throw error;

  const byDay = { SABATO: [], DOMENICA: [] };
  data.forEach((p) => {
    if (byDay[p.day]) byDay[p.day].push(p.place);
  });
  return byDay;
}

/**
 * Si iscrive agli aggiornamenti della tabella members: quando un altro
 * operatore salva, la callback viene richiamata. Sostituisce il refresh
 * manuale della 1.x.
 */
function listenMembers(callback) {
  // Un incasso cambia le righe di tutta la famiglia, cioè un evento per riga: si
  // aspetta che la raffica finisca e si ricarica una volta. E mai due insieme: una
  // lettura più vecchia che arriva dopo coprirebbe quella nuova.
  let waiting = null, inProgress = false, still = false;
  const reload = async () => {
    if (inProgress) { still = true; return; }
    inProgress = true;
    try { await callback(); } catch { /* la pagina dice da sé i suoi errori */ }
    inProgress = false;
    if (still) { still = false; reload(); }
  };
  return sb
    .channel("soci-live")
    .on("postgres_changes", { event: "*", schema: "public", table: "members" }, () => {
      clearTimeout(waiting);
      waiting = setTimeout(reload, 400);
    })
    .subscribe();
}

/**
 * true se l'errore viene dalla rete e non dal database: richiesta mai partita («Failed to fetch» in
 * Chrome, «NetworkError» in Firefox, «Load failed» in Safari) o interrotta dal tempo massimo di
 * fetchWithWaiting(). In questi casi non si sa se la richiesta è arrivata.
 */
function isNetworkError(error) {
  return ["TimeoutError", "AbortError"].includes(error?.name)
    // supabase-js riporta l'errore del browser come «<nome>: <messaggio>». Solo questi: anche il database
    // ha errori che parlano di «aborted» e «timeout», e quelli vanno mostrati come sono.
    || /^(TypeError: )?(Failed to fetch|NetworkError when attempting|Load failed)|^(TimeoutError|AbortError): /.test(error?.message || "");
}

/** Errore leggibile a partire da un errore Supabase. */
function errorMessage(error) {
  if (!error) return "Errore sconosciuto";
  if (error.code === "PGRST301" || error.status === 401) {
    return "Sessione scaduta: effettuare di nuovo l'accesso.";
  }
  if (isNetworkError(error)) {
    return "Connessione assente o troppo lenta: controllare la rete e riprovare.";
  }
  return error.message || String(error);
}
