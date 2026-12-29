// Fogli Excel dei soci per le gite (web/stampe.html). Solo funzioni pure,
// senza pagina: le prova `node web/test-stampe.js`.

/**
 * I pulsanti della pagina, uno per giorno. Sabato e domenica hanno le
 * partenze e i corsi; il martedì né l'una né l'altra cosa. Ogni giorno ha
 * anche il foglio jolly, che vale per tutti i giorni: al massimo tre fogli.
 */
const PRINT_DAYS = {
  SABATO:   { nome: "Sabato",   giorni: ["SABATO"],   corsi: true, partenze: true },
  DOMENICA: { nome: "Domenica", giorni: ["DOMENICA"], corsi: true, partenze: true },
  MARTEDI:  { nome: "Martedì",  giorni: ["MARTEDI"] },
};

/** La colonna del socio con la partenza di quel giorno. */
const DEPARTURE_COLUMN = { SABATO: "saturday_departure", DOMENICA: "sunday_departure" };

/**
 * "  asti " → "ASTI". Le partenze sono scritte nel form con le caselle, ma
 * quelle arrivate dal vecchio foglio no: senza ripulirle, un refuso di
 * maiuscole o di spazi aprirebbe un gruppo a parte per una persona sola.
 */
function departureName(text) {
  return String(text || "").trim().replace(/\s+/g, " ").toUpperCase();
}

/**
 * Le partenze scritte nella scheda: chi ne spunta due le ha separate da virgola («ASTI, FELIZZANO», vedi
 * selectedDepartures() in index.html). Ognuna ripulita come departureName(), senza doppioni; «NO» nei fogli vecchi vuol
 * dire nessuna partenza.
 */
function departureList(text) {
  return [...new Set(String(text || "").split(",").map(departureName).filter((p) => p && p !== "NO"))];
}

/**
 * Nome del foglio di lavoro Excel: "Partenza da NIZZA M." → "NIZZA M.". Excel
 * rifiuta [ ] : * ? / \ e più di 31 caratteri, e il file non si aprirebbe.
 */
function excelSheetName(titleText, usedItems = null) {
  const base = String(titleText || "").replace(/^Partenza da /, "").replace(/[[\]:*?/\\]/g, " ").trim().slice(0, 31) || "Foglio1";
  if (!usedItems) return base;
  // Nello stesso file due fogli non possono chiamarsi uguale (anche a parte le
  // maiuscole): «ASTI/CENTRO» e «ASTI:CENTRO» diventano «ASTI CENTRO» e «ASTI CENTRO 2».
  let nome = base;
  for (let n = 2; usedItems.has(nome.toLowerCase()); n++) nome = `${base.slice(0, 31 - String(n).length - 1).trim()} ${n}`;
  usedItems.add(nome.toLowerCase());
  return nome;
}

/**
 * Il titolo in cima al foglio scaricato, come lo chiamano al club: "CORSI
 * SABATO", "ABBONAMENTI DOMENICA", "ABBONAMENTI JOLLY". Prima c'era tutto
 * (giorno, foglio, nota, partenza) e non si capiva; la partenza resta nel nome
 * del foglio di lavoro (nomeFoglioExcel).
 */
function excelTitle(keyName, titleText) {
  if (titleText === "Jolly") return "ABBONAMENTI JOLLY";
  return `${titleText === "Corsisti" ? "CORSI" : "ABBONAMENTI"} ${PRINT_DAYS[keyName].nome.toUpperCase()}`;
}

/**
 * Le gite fatte coi suoi abbonamenti di quei giorni (pass_status.day:
 * "DOMENICA", "JOLLY"): "1/5", con due abbonamenti "5/5, 1/5". Sul pullman
 * si vede se ne ha ancora. Vuoto se non ne ha.
 */
function tripsDone(passList, memberId, dayList) {
  return passList
    .filter((a) => a.member_id === memberId && dayList.includes(a.day) && a.trips_total)
    .map((a) => `${a.trips_used}/${a.trips_total}`).join(", ");
}

/**
 * I soci degli sci club scelti per i fogli (dalla 3.18, print_clubs() nel database): «donbosco» chi non ha uno sci
 * club affiliato, «tutti» tutti, altrimenti l'id di uno sci club. Senza scelta vale «donbosco».
 */
function clubMembers(members, choice) {
  if (choice === "tutti") return members;
  // club_id arriva come numero, la scelta come testo.
  if (choice && choice !== "donbosco") return members.filter((s) => s.club_id != null && String(s.club_id) === String(choice));
  return members.filter((s) => !s.club_id);
}

const perNome = (a, b) => `${a.last_name} ${a.first_name}`.localeCompare(`${b.last_name} ${b.first_name}`, "it");

/** Gli anni compiuti: "2016-12-25" il 24/12/2026 → 9. Vuoto senza data di nascita. */
function ageOf(iso, today = new Date()) {
  if (!iso) return "";
  const [y, m, d] = String(iso).slice(0, 10).split("-").map(Number);
  return today.getFullYear() - y - (today.getMonth() + 1 < m || (today.getMonth() + 1 === m && today.getDate() < d) ? 1 : 0);
}

/** Il corso scritto in un modo solo; «NO» nei fogli vecchi vuol dire niente corso. */
const courseName = (s) => (departureName(s.course_type) === "NO" ? "" : departureName(s.course_type));
/** Il corso in un foglio: negli abbonamenti anche il giorno, perché può non essere quello del foglio. */
const courseIn = (s, { abbonamenti }) => courseName(s) && courseName(s) + (abbonamenti && s.course_day ? ` (${s.course_day})` : "");

/**
 * Contenuto dei fogli (dalla 3.39): si sceglie in Gestione › Fogli pullman (fogli.html) e sta nella tabella
 * print_sheets, una riga per foglio: i corsisti e, con una scelta sola, abbonamenti del giorno e jolly.
 * Le colonne possibili: [chiave, intestazione, valore(socio, { partenze, gite, abbonamenti })]. Una chiave nuova va anche nel
 * vincolo print_sheets_valid di schema.sql.
 */
const SHEET_FIELDS = [
  ["tessera", "N. tessera", (s) => s.card_number || ""],
  ["cognome", "Cognome", (s) => s.last_name],
  ["nome", "Nome", (s) => s.first_name],
  ["partenza", "Partenza", (s, { partenze }) => partenze.get(s.id) || ""],
  ["corso", "Corso", courseIn],
  ["luogo", "Luogo di nascita", (s) => s.birth_place || ""],
  ["nascita", "Data di nascita", (s) => dataExcel(s.birth_date)],
  ["eta", "Età", (s) => ageOf(s.birth_date)],
  ["gite", "Gite fatte", (s, { gite }) => gite(s.id)],
  ["telefono", "Telefono", (s) => s.phone_full || ""],
  ["note", "Note", (s) => s.notes || ""],
];
const SHEET_KINDS = {
  corsisti: { nome: "Corsisti", campi: SHEET_FIELDS.filter(([key]) => key !== "gite") },
  abbonamenti: { nome: "Abbonamenti e jolly", campi: SHEET_FIELDS },
};
/**
 * I livelli dei gruppi (dalla 3.40), quanti e nell'ordine che si vuole: { chiave: [nome, titolo di chi non ha il dato,
 * valori(socio, { partenze, abbonamenti })] }. Più valori: il socio sta in ognuno, come chi ha due partenze. Una chiave nuova va anche
 * nel vincolo print_sheets_valid di schema.sql.
 */
const SHEET_GROUPS = {
  partenza: ["Partenza", "Senza partenza", (s, { partenze }) => departureList(partenze.get(s.id))],
  corso: ["Corso", "Senza corso", (s, context) => [courseIn(s, context)].filter(Boolean)],
  eta: ["Età", "Senza data di nascita", (s) => (s.birth_date ? [ageOf(s.birth_date)].map((n) => `${n} ${n === 1 ? "anno" : "anni"}`) : [])],
};
/** L'ordine dei soci; a pari merito per cognome e nome, e chi non ha il dato in fondo. */
const SHEET_ORDERS = {
  cognome: ["Cognome e nome", () => 0],
  tessera: ["Numero di tessera", (a, b) => (Number(a.card_number) || Infinity) - (Number(b.card_number) || Infinity) || 0],
  eta: ["Età, dai più piccoli", (a, b) => (b.birth_date || "").localeCompare(a.birth_date || "")],
};
const fieldLabel = (key) => SHEET_FIELDS.find(([k]) => k === key)[1];

/** Le righe di print_sheets per foglio: { corsisti: { fields, sort_by, group_by }, abbonamenti: … }. */
function sheetConfigs(rows) {
  return Object.fromEntries(Object.entries(SHEET_KINDS).map(([kind, { campi: known }]) => {
    const row = rows.find((r) => r.sheet === kind);
    if (!row || !SHEET_ORDERS[row.sort_by]) throw new Error(`configurazione dei fogli «${kind}» non trovata`);
    // Un campo di una versione più nuova del sito si lascia cadere.
    return [kind, { ...row, fields: [...new Set(row.fields)].filter((key) => known.some(([k]) => k === key)),
      group_by: [...new Set(row.group_by)].filter((key) => SHEET_GROUPS[key]) }];
  }));
}

const sheetKind = (sheet) => (sheet.titolo === "Corsisti" ? "corsisti" : "abbonamenti");

/**
 * Le righe di un foglio di lavoro secondo la configurazione: titolo, nomi delle colonne, soci. Coi gruppi, prima di
 * ogni gruppo una riga «CORSO SCI ADULTI: 9», e dentro i gruppi del livello dopo; `sezioni` dice quali righe sono e a
 * che livello ([[riga, livello], …], dal livello 0). Colonna e livello della partenza ci sono solo nel foglio «Tutti»:
 * negli altri è già il nome del foglio, e il martedì non c'è.
 */
function sheetTable(keyName, sheet, group, configs, passList) {
  const { fields, sort_by: sortBy, group_by: groupBy } = configs[sheetKind(sheet)];
  const here = (key) => key !== "partenza" || group.tutti;
  const columns = fields.filter(here).map((key) => SHEET_FIELDS.find(([k]) => k === key));
  const context = { partenze: group.partenze, gite: (id) => tripsDone(passList, id, sheet.gite || []),
    abbonamenti: sheetKind(sheet) === "abbonamenti" };
  const rows = [[excelTitle(keyName, sheet.titolo)], columns.map(([, label]) => label)];
  const sections = [];
  const addRows = (people, [level, ...deeper], depth) => {
    if (!level) { rows.push(...people.map((s) => columns.map(([, , theValue]) => theValue(s, context)))); return; }
    const [, missing, valuesOf] = SHEET_GROUPS[level];
    const byValue = new Map();
    for (const s of people) {
      const values = valuesOf(s, context);
      for (const v of values.length ? values : [""]) byValue.set(v, [...(byValue.get(v) || []), s]);
    }
    // Chi non ha il dato in fondo; «9 anni» prima di «10 anni».
    for (const v of [...byValue.keys()].sort((a, b) => (!a) - (!b) || a.localeCompare(b, "it", { numeric: true }))) {
      sections.push([rows.length, depth]);
      rows.push([`${v || missing}: ${byValue.get(v).length}`]);
      addRows(byValue.get(v), deeper, depth + 1);
    }
  };
  addRows([...group.soci].sort((a, b) => SHEET_ORDERS[sortBy][1](a, b) || perNome(a, b)), groupBy.filter(here), 0);
  return { rows, sezioni: sections };
}

/**
 * Soci in gruppi per partenza, "Senza partenza" in fondo: chi non l'ha deve
 * esserci lo stesso. `righe` sono coppie [socio, giorni]: la partenza è quella
 * di quei giorni. Senza partenze (martedì), un gruppo solo senza titolo.
 * Dentro ogni gruppo, per cognome e nome, una riga per persona.
 */
function groupsByDeparture(rows, withDepartures) {
  if (!rows.length) return [];
  const byDeparture = new Map();
  for (const [member, dayList] of rows) {
    // Chi ha due partenze sta nel foglio di ognuna: un foglio «ASTI, FELIZZANO» non è di nessun pullman.
    const places = withDepartures ? new Set(dayList.flatMap((g) => departureList(member[DEPARTURE_COLUMN[g]]))) : new Set();
    for (const placeName of places.size ? places : [""]) {
      if (!byDeparture.has(placeName)) byDeparture.set(placeName, new Map());
      byDeparture.get(placeName).set(member.id, member);
    }
  }
  return [...byDeparture.keys()]
    .sort((a, b) => (!a) - (!b) || a.localeCompare(b, "it"))
    .map((placeName) => ({
      titolo: placeName ? `Partenza da ${placeName}` : withDepartures ? "Senza partenza" : "",
      soci: [...byDeparture.get(placeName).values()].sort(perNome),
    }));
}

/**
 * L'elenco intero di un foglio, primo nel file (richiesta del 19/11/2026): tutti, per cognome, con la partenza
 * di quei giorni scritta accanto, vuota per chi non l'ha. La partenza non è obbligatoria: chi non l'aveva finiva
 * solo nell'ultima linguetta, «Senza partenza», e aprendo il file sembrava che mancasse.
 */
function allGroup(rows) {
  return { titolo: "Tutti", tutti: true, soci: rows.map(([member]) => member).sort(perNome),
    partenze: new Map(rows.map(([member, dayList]) => [member.id,
      [...new Set(dayList.flatMap((g) => departureList(member[DEPARTURE_COLUMN[g]])))].join(", ")])) };
}

/** Quanti soci ha un foglio: persone, non righe (chi è in «Tutti» e in una partenza conta una volta). */
function sheetPeople(sheet) {
  return new Set(sheet.gruppi.flatMap((g) => g.soci.map((s) => s.id))).size;
}

/** L'anteprima sotto il pulsante di un giorno, una voce per file: ["Corsisti: 5", "Abbonamenti 5 gite: 6", "Jolly: 4"]. */
function previewParts(keyName, members, passList) {
  return daySheets(keyName, members, passList).map((f) => `${f.titolo}: ${sheetPeople(f)}`);
}

/**
 * I fogli di un pulsante, in ordine: [{ titolo, nota, gite, gruppi }]. `gite`:
 * i giorni degli abbonamenti di cui contare le gite fatte (giteFatte), solo nei
 * fogli degli abbonamenti.
 *   - Corsisti: chi fa il corso quel giorno (sabato e domenica);
 *   - Abbonamenti 5 gite: chi ha un abbonamento di quel giorno;
 *   - Jolly: chi ha il jolly, sempre.
 * `soci` sono i soci della stagione (members), `abbonamenti` le righe di
 * pass_status (member_id, day). Un foglio senza nessuno resta, con i gruppi
 * vuoti: la pagina lo stampa con "Nessuno", così si sa che non manca.
 */
function daySheets(keyName, members, passList) {
  const g = PRINT_DAYS[keyName];
  if (!g) return [];
  const daysOf = new Map();   // socio -> giorni dei suoi abbonamenti
  for (const a of passList) {
    if (!daysOf.has(a.member_id)) daysOf.set(a.member_id, new Set());
    daysOf.get(a.member_id).add(a.day);
  }
  const sheets = [];
  if (g.corsi) {
    sheets.push({ titolo: "Corsisti", righe: members
      // «NO» nei fogli vecchi vuol dire niente corso, come nelle viste del database.
      .filter((s) => s.course_type && s.course_type.toUpperCase() !== "NO" && g.giorni.includes(s.course_day))
      .map((s) => [s, [s.course_day]]) });
  }
  sheets.push({ titolo: "Abbonamenti 5 gite", gite: g.giorni, righe: members
    .map((s) => [s, g.giorni.filter((d) => daysOf.get(s.id)?.has(d))])
    .filter(([, dayList]) => dayList.length) });
  sheets.push({ titolo: "Jolly", nota: "valido per tutti i giorni", gite: ["JOLLY"], righe: members
    .filter((s) => daysOf.get(s.id)?.has("JOLLY"))
    .map((s) => [s, g.giorni]) });
  // Con le partenze (sabato e domenica) prima l'elenco intero, poi un foglio per pullman; senza, il gruppo unico
  // è già l'elenco intero.
  return sheets.map(({ titolo: titleText, nota: note, gite: tripList, righe: rows }) => ({ titolo: titleText, nota: note, gite: tripList,
    gruppi: [...(g.partenze && rows.length ? [allGroup(rows)] : []), ...groupsByDeparture(rows, g.partenze)] }));
}
