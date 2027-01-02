# Sviluppo — come si lavora su questo repository

Per chi mette le mani al codice (persone o assistenti). Cosa fa il sito: `README.md`;
in breve per una sessione nuova: `PROJECT-CONTEXT.md`; cosa c'è da fare: `TODO.md`.

## Regole di lavoro

- **Prima la sicurezza, poi le prestazioni.** Il gestionale tiene dati personali sensibili, anche di
  minori: li legge solo chi è registrato e ha il permesso. Nessuna ottimizzazione toglie o scavalca un
  controllo (RLS, `can()`, privilegi di `anon`): a parità di permessi si sceglie la più veloce, mai il
  contrario. Il pericolo principale non sono i volontari ma un esterno: il repository e la chiave `anon`
  sono pubblici, quindi chiunque può chiamare l'API di Supabase. Senza accesso non deve uscire nessun dato,
  e nel repository non entrano dati personali né segreti. Una funzione `security definer` nuova vuole il
  suo `can()`, `execute` tolto ad `anon` e una prova in `supabase/test_ruoli.sh`. Prima del push di
  modifiche a dati o permessi: `/security-review`.
- Commit locali liberi, limitati ai file interessati: non pubblicano niente. Prima di ogni push
  controllare `git status`, completare la review e avere il sì dell’utente. Rispettare le sue
  autorizzazioni anche per PR, merge e pubblicazione. Conservare separati i commit RED e GREEN.
- Messaggi di commit: Conventional Commits in italiano, con un corpo che spiega il perché
  (vedi `git log`).
- Interfaccia, commenti e variabili JS in **italiano**; nomi del database in **inglese**. I
  commenti spiegano il perché, in prosa: mantenere lo stesso stile.
- Le richieste nuove si scrivono **in cima** a `TODO.md`. Quando una cosa è fatta si toglie
  dal TODO: la storia resta nei commit.
- Rami (dal 12/11/2026, regola valida per tutti i progetti): il ramo predefinito è `main`,
  uguale all'ultimo rilascio; ogni versione si sviluppa su `release/v<versione>` creato da
  `main`; a lavoro unito il ramo si cancella (`gh pr merge --merge --delete-branch`).
- `gh` serve per seguire i deploy: `gh run list --workflow deploy-pages.yml --limit 3`.

## Rilasciare una versione (dalla 3.0.1)

1. `git switch -c release/v<versione> main` e push del ramo; si lavora e si committa lì.
2. PR verso `main` (`gh pr create --base main`): sulla PR il workflow `deploy-pages.yml`
   costruisce il sito e fa girare le prove, senza pubblicare.
3. Con la CI verde, merge con un commit di merge, mai squash (resta la storia RED/GREEN):
   `gh pr merge --merge`.
4. Tag su `main`: `git tag -a v<versione> origin/main -m "riassunto"` e
   `git push origin refs/tags/v<versione>`. Il tag avvia il rilascio: il workflow pubblica il
   sito e `web/versione.json` dice `v<versione>`.
5. Correzioni urgenti a una versione pubblicata: `hotfix/v<x.y.z>` dal tag, stessa PR.

Fino alla 3.0.0 si pubblicava da un ramo `X.Y-SNAPSHOT` con il merge in `dev` (rami cancellati il
16/11/2026): la storia resta nei tag `2.5` … `2.9` e `v3.0.0`.

La versione online si vede in Gestione > Amministrazione (`web/versione.json`).

GitHub Pages fa tenere i file nella cache del browser per 10 minuti: una pagina nuova con un
`shared.js` vecchio si rompe ("nomiBarra is not defined", 15/10/2026). Per questo le pagine chiedono
script e fogli di stile con `?v=AAAAMMGGx`: **cambiato un `.js` o un `.css`, cambiare il numero in
tutte le pagine** (`sed -i 's/?v=VECCHIO/?v=NUOVO/g' web/*.html ricerca/*.html`).

## Calendari social (3.36.0)

Il generatore condiviso `monthK()` in `web/social-templates.js` produce post e story con date
come «Dom 3/01»: giorno senza zero iniziale, mese a due cifre. Le etichette sono più larghe;
le località lunghe vanno a capo. L'avviso «Gite e mete soggette alle condizioni meteo e di innevamento» (dalla 3.37.1)
è un riquadro rosso pieno con testo bianco, inclinato leggermente, a destra dell'elenco.
`fit()` riutilizza il posizionamento anticollisione della quota per spostarlo e, se necessario,
ridurlo. Se non trova spazio, l'anteprima segnala l'eccesso: controllarla prima di scaricare.
Prove: `web/test-social.js` e `test-browser/social-calendario.js`, post e story, desktop e mobile.

## Database

- La connessione di produzione sta in `supabase/.postgre_connect` (fuori da git, **non
  stamparla**): `DB="$(cat supabase/.postgre_connect)"`. Utente di sola lettura per i
  controlli: `supabase/.monitor_connect` (`supabase/scripts/controlli.sh`).
- Applicare lo schema, in una transazione:
  `psql "$DB" -X -1 -v ON_ERROR_STOP=1 -q -f supabase/schema.sql`, poi
  `psql "$DB" -X -q -c "notify pgrst, 'reload schema';"`.
- Prima di cambiare dati: backup con `\copy public.<tabella> to 'file.csv' csv header` in
  `supabase/migration/backup-AAAA-MM-GG/` (fuori da git), e conteggi prima e dopo.
- `schema.sql` si riapplica per intero: le colonne nuove vanno anche in `alter table ... add
  column if not exists`, i check scritti nel `create table` si rimpiazzano con `drop constraint
  if exists` + `add constraint`, gli spostamenti di dati sono UPDATE rieseguibili.
- Dopo un caricamento da Excel (`supabase/scripts/generate_migration.py`) rilanciare
  `schema.sql`: crea le righe di `member_passes` dagli abbonamenti scritti nella colonna del socio.
  Le tessere già nel listino restano come sono; una tessera nuova del foglio entra col prezzo
  pieno (assicurazione dentro) e senza assicurazione: in Impostazioni sceglierla e abbassare la
  quota. I prezzi sono in euro interi (il database rifiuta i centesimi).
- Backup automatico: `.github/workflows/backup-db.yml` su `main`, martedì, giovedì e sabato
  (frase in `supabase/.backup_passphrase`): il dump cifrato e `dati-AAAA-MM-GG.7z` con ogni
  tabella per Excel (`supabase/scripts/esporta-tutto.sh`). Seconda copia sul PC del club
  (`supabase/scripts/scarica-backup.sh`, timer di systemd) e, col secret `RCLONE_CONFIG`, su
  Google Drive. Come leggerli e rimetterli: `docs/BACKUP.md`.
- Test: `./supabase/test_ruoli.sh` (ruoli, RLS e trigger in Postgres su docker),
  `./supabase/test_backup.sh` (backup leggibili e copia sul PC).

## Modello dati da ricordare

- Listino `prices`: categorie `TESSERA`, `FAMIGLIA`, `ABBONAMENTO`, `CORSO`, `PRESCIISTICA`.
  `min_role` solo sulle tessere (es. TESSERA DIRETTIVO = admin); `insurance` dice in che lista
  dell'assicurazione va la tessera (`insurances.code`). Dalla 2.8 il prezzo di una tessera è la sola
  quota: il socio paga quota + assicurazione (`card_price()`, letto dalle pagine come
  `price:card_price`), tranne con `insurance_paid = false` (il direttivo, la paga il club). Le
  assicurazioni (`insurances`: nome, prezzo) si aggiungono e si tolgono da Impostazioni. `position`
  è l'ordine della voce come sul modulo di carta (vuoto = in fondo, per prezzo). Gli abbonamenti ricavano `trips`/`day` dal nome (trigger
  `fill_pass_details`). I soci tengono le voci per nome: rinominare una voce rinomina anche le
  scelte dei soci e gli abbonamenti della stagione aperta (trigger `rename_price_choices`).
- Telefono (dalla 3.42.0): `members.phone` è il numero senza prefisso, `phone_prefix` il prefisso (`+39` se non si dice
  altro), `phone_full` i due insieme, calcolata: è quella da leggere per chiamare, WhatsApp, cercare e mostrare. Un numero
  scritto col prefisso lo divide `normalize_member_text()`, da qualunque strada arrivi.
- `members`: una colonna per categoria (`card_type`, `family_discount`, `pass_type`,
  `preski_type`, `course_type`, `course_day`); partenze `saturday_departure` /
  `sunday_departure` (testo separato da virgole); `total` salvato dalla pagina (o scritto a
  mano, `total_manual`), `paid`, `balance` generata; `payer_id` = capofamiglia; `enrolled_at`
  decide la stagione; `name_key` per trovare i doppioni. Dalla 3.24 `notes` (testo libero, al massimo 500 caratteri: nella
  pagina e, dalla 3.28, nel vincolo `members_notes_length`) è il campo «Note» della scheda: si salva com'è scritto, vuoto è null, non si azzera alla
  chiusura della stagione e compare anche nei risultati della ricerca (`SEARCH_COLUMNS`), in Cerca socio
  (`ricerca/index.html`) e nel pannello gite (`ricerca/gite.html`, colonna `notes` in fondo alla vista
  `trip_passes`), sempre con `noteHtml()` di `ricerca/comune.js` o `esc()`. Dalla 3.25 è anche fra le
  colonne a scelta dell'Elenco soci (`LIST_COLUMNS` in `elenco.html`, spenta di partenza), quindi anche
  nell'Excel filtrato; dalla 3.26 l'Excel completo la ha nel gruppo NOTE, in fondo. Non va nel PDF
  «Scarica»: la scheda scaricata è per il socio, la nota è per i volontari.
- Excel completo dell'Elenco soci (`SUMMARY_GROUPS` in `elenco.html`): dalla 3.26 il gruppo FAMIGLIA ha «Nucleo
  familiare» (`familyLabel()`: nome e tessera del capofamiglia, «non tesserato» se fuori elenco) e «Ruolo»
  (Capofamiglia / A carico), presi dai nuclei di `buildHouseholds()` tramite `householdOf`; vuote per chi è da
  solo. L'ordine resta per numero di tessera.
- Viste: `households`, `season_totals`, `card_counts`, `pass_counts`, `course_counts`,
  `preski_counts`, `departure_counts`, `admin_summary` (incasso corsi = solo categoria CORSO),
  `open_season`, `trip_passes`.
- Chiusura stagione `close_season('CHIUDI STAGIONE')`: archivia in `season_history` e
  `season_breakdown` e azzera i dati di stagione dei soci.
- Ruoli: `superadmin`, `admin`, `tesoriere`, `assicurazione`, `gite` ("Utente"), `social`;
  permessi in `role_permissions()` e nella matrice di Gestione > Ruoli (`role_grants`); le
  pagine li controllano con `requirePermission()`. Dettagli in `docs/ACCOUNT.md`. Dalla 2.8 una
  voce della barra = un permesso: `cerca` (Cerca socio), `gite` (pannello gite: solo lui segna le
  gite e vende abbonamenti dal telefono), `stampe`; prima `gite` le apriva tutte e tre. I nomi
  delle voci si cambiano in Gestione > Ruoli (`nav_labels`, `menuLabels()` in `shared.js` e
  `ricerca/comune.js`); senza nome vale quello scritto nelle pagine.
- Password iniziale da cambiare: riga in `pending_password_changes` (la mettono i trigger su
  `auth.users` e `reset_password()`, la toglie il cambio vero della password); `my_access()` la
  restituisce come `change_password` e le guardie delle pagine mandano a `password.html`.

## Bilancio: post collegati, spese anticipate, fatture (dal 12/11/2026)

- Un movimento si collega a un post qualsiasi di Social (`ledger_entries.social_event_id`): in
  Bilancio con la tendina, che legge `ledger_social_events()` perché il tesoriere non vede
  `social_events`; in Social col riquadro «Spese» di ogni post salvato. Il rimborso dallo
  sponsor esiste solo sulle campagne.
- Spesa anticipata da un socio: `advanced_by` (chi ha pagato) e `refunded_on` (quando il club
  gliel'ha restituita), solo per le uscite. In alto il totale ancora da rimborsare.
- Rubrica delle persone da rimborsare (dalla 3.5.0): «Anticipata da» si sceglie da `ledger_people`
  (cognome e nome, anche senza account), con «Aggiungi una persona…» in una finestra. Le stesse
  parole in qualunque ordine sono la stessa persona (`person_key()`, indice unico). La spesa salva
  `advanced_by_id`; il trigger `ledger_entries_person` scrive il nome in `advanced_by` (lo leggono
  l'elenco e l'Excel) e, se arriva solo il testo, ritrova o crea la persona. `link_ledger_advances()`
  collega le spese scritte col solo nome. Il riquadro in alto dice quanto spetta a ciascuno.
- Fatture in PDF nel database (`ledger_receipts`, al massimo 2 MB, iniziano con `%PDF`), così
  stanno nel backup cifrato senza altre chiavi; si scrivono con `set_ledger_receipt()` e si
  leggono con `ledger_receipt()`, in base64, col permesso bilancio. Il piano gratuito ha 500 MB
  di database: tenerlo d'occhio. Nel backup Excel i PDF vanno nella cartella `fatture/`.
- Quanto ha ricevuto una persona (dalla 3.31.0, richiesta del 10/12/2026): il rimborso non si scrive
  come entrata del club, perché sbaglierebbe il saldo del doppio dell'importo, né come uscita, perché
  la spesa anticipata lo è già. «Mostra la persona» (`#filtroPersona`, solo chi ha spese anticipate
  o rimborsi nella stagione) mostra le sue spese e una riga «Rimborso ricevuto» per ogni
  `ledger_refunds` con `refund_date` dall'inizio della stagione, senza segno né Elimina; in fondo
  `personTotals()`: spese anticipate, ricevuto dal club (rimborsi e spese segnate a mano, cioè
  `refunded_on` senza `refund_id`) e ancora da avere o credito, da `ledger_refund_balance` come nel
  riquadro in alto. Con una voce scelta solo le spese di quella voce e il loro totale. Solo la pagina:
  database e cifre in alto non cambiano. Prove: `bilancio-persona.js`, `test-reale/bilancio-persona.js`.
- Movimenti raggruppati per post (dalla 3.31.0): con «Raggruppa per post collegato» (`#raggruppaPost`,
  attivo) i movimenti dello stesso `social_event_id`, almeno due fra quelli mostrati, sono una riga
  `tr.riga-post` al posto del più recente (`postRows()`: titolo, quanti, dal primo all'ultimo, fatture
  allegate, netto) e le loro righe `tr.nel-post` nascoste; il pulsante `data-post` con `aria-expanded`
  le apre e `openPosts` le tiene aperte quando l'elenco si ridisegna. Sul telefono `tr[hidden]` va
  rimesso a `display: none`, perché le schede di brand.css mettono `display: block`. Al 10/12/2026 i 25
  movimenti della stagione diventano 9 righe. Prove: `bilancio-post.js`, `test-reale/bilancio-post.js`.
- In produzione il Bilancio ce l'hanno i ruoli admin e assicurazione, non il tesoriere (`role_grants`
  al 10/12/2026): le prove reali del Bilancio girano col ruolo admin.
- Dalla 3.32.0 (richiesta del 10/12/2026), con «Mostra la persona» le tre cifre di `personTotals()` stanno in cima
  all'elenco (`tr.riepilogo`) e `notes()` non ripete «a COGNOME NOME» nelle righe.
- Modifica dei movimenti (dalla 3.32.0): «Modifica» (`data-azione="modifica"`) chiama `startEdit()`, che riempie il
  modulo «Aggiungi» e mette in `editing` l'id; `add()` allora fa `update(...).eq("id", editing).select("id")` invece
  dell'insert, e senza righe aggiornate (movimento eliminato altrove) lo dice. Il database non è cambiato: la regola
  `ledger_entries_update` c'era già e il trigger `ledger_entries_settle` ricalcola i rimborsi della persona quando
  cambiano importo, data, tipo o persona. Una voce, un post o una persona che non sono più fra le scelte entrano nella
  tendina solo per quella modifica (`data-solo-modifica`) e `stopEdit()` li toglie. Una fattura scelta durante la
  modifica sostituisce quella allegata (`set_ledger_receipt`, on conflict). Prove: `bilancio-modifica.js`.

## Interfaccia: scelte da non disfare

- Token in `web/brand.css` (ricopiati in `ricerca/stile.css`, i due siti non condividono
  file); contrasti in `docs/brand-guidelines.md`. Focus = anello blu scuro 3px + alone giallo.
- Corpo 17px e **pulsante A+** nella barra di ogni pagina `web/` (17/19/21px su
  `html[data-testo]`): le misure delle pagine vanno in **rem**; barra e menu restano in px.
- Dalla 3.0: barra in alto e menu a colonna a sinistra (blu, `--barra-h` e `--menu-l` in
  `brand.css`); sul telefono il menu è un pannello («Menu», `openMenu()`). L'HTML della barra e
  del menu è uguale in tutte le 13 pagine, con la voce aperta già segnata: si cambia in tutte
  insieme. Stile Material (4px pulsanti e campi, 8px schede, pulsanti in maiuscolo) e tema
  scuro (`html[data-tema="scuro"]`, `toggleTheme()`, `--blu-pieno`/`--ok-pieno`/`--errore-pieno`
  per i fondi sotto le scritte bianche). Prove: `test-browser/menu.js`,
  `test-reale/stile-tutte.js`, `telefono-tutte.js` (390 px), `scuro-tutte.js`.
- Conferme sempre in una finestra sopra la pagina (`ask()` in `shared.js` o `<dialog
  class="finestra">`), mai `confirm()`: un browser che blocca le finestre risponde "no" da solo.
- Pagina Soci: si salva solo se la scheda non è cambiata da quando è aperta (`updated_at`
  letto all'apertura); se Pagamenti, il pannello gite o l'Assicurazione l'hanno toccata, avviso
  e niente scritto.
- Errori (`showToast(..., "is-danger")`) restano finché non si preme Chiudi; le conferme
  spariscono dopo 8 secondi.
- Sezioni colorate (`.sezione`, `.striscia`, `.corpo` in `brand.css`): il nome in una striscia
  piena in alto, il colore dice di cosa si parla ed è lo stesso in tutto il sito (blu persone,
  verde tessera e assicurazione, viola gite e corsi, arancio soldi). Le usano Soci, Riepilogo,
  Assicurazione e Bilancio; non servono dove la pagina ha una sola parte o ha già i suoi colori.
- Pagina Soci, provincia di nascita e di residenza (dalla 3.10.1): segue sempre la città, vuota o già scritta
  (`syncProvince()` in `index.html`), uscendo dal campo («change» e «blur»: la città riscritta uguale non dà
  «change») e al Salva prima di ogni controllo (`settleProvinces()`). Non mentre si scrive: a metà parola un altro
  comune (CASTELNUOVO è in TN) la riscriverebbe. Ordine: resta la provincia scritta se ha un comune con quel nome
  (SAMONE in AO e in TN); poi la più usata con la città nelle schede (`member_places`), perché CALLIANO (AT) dal
  2021 è CALLIANO MONFERRATO e nell'elenco di oggi «CALLIANO» è solo in TN; poi l'elenco ufficiale. Città
  sconosciuta o stato estero: invariata. Il CAP cambia solo se cambia la città. Prova: `provincia-dalla-citta.js`.
- Database, analisi del 24/11/2026 (3.12.1): con 5760 schede e 103 iscritti tutte le query stanno sotto i 30 ms.
  - Ricerca soci: indici trigram (`pg_trgm` nello schema `extensions`, GIN) su `last_name`, `first_name`, `tax_code`
    e `name_key`, perché `ilike '%…%'` non usa i btree; in produzione con `create index concurrently` e poi
    `analyze public.members` (senza statistiche il piano li ignora).
  - Colonne lette: la ricerca chiede `SEARCH_COLUMNS` (`index.html`), Pagamenti `MEMBER_COLUMNS` (`admin.html`: una
    colonna nuova usata dalla pagina va aggiunta lì), Social dopo un salvataggio rilegge `LIST_COLUMNS` senza la foto
    (fino a 400 kB in base64) e tiene quella del modulo. `select *` resta solo dove serve tutto (scheda del socio) o
    su viste di poche righe.
  - Niente N+1: Pagamenti legge familiari e capofamiglia con `in()` a blocchi (`inPieces()`).
  - Niente CLUSTER né partizioni: le tabelle stanno in memoria (members 2,5 MB) e CLUSTER non si mantiene da solo.
    Indici sulle chiavi esterne verso tabelle minuscole (`social_events.sponsor_id`, `prices.insurance`,
    `members.preski_insurance`, `insurance_lists.kind`) non servono: si usano solo eliminando uno sponsor o
    un'assicurazione.
  - Da sapere: `social_events` pesa 14 MB per le foto in base64; spostarle in Supabase Storage sarebbe un lavoro a parte.
- Sci club affiliati (dalla 3.12.0, 23/11/2026): club che si sono uniti al nostro (Sci Club Moncalvo); i loro soci
  li tesseriamo e li incassiamo noi, il bilancio non cambia. Tabella `affiliated_clubs` (letta come `insurances`,
  scritta solo da `gestione`, riquadro in Impostazioni) e `members.club_id` con `on delete restrict` (un club con
  soci non si elimina, 23503); la chiusura della stagione non lo azzera e archivia i soci per club in
  `season_breakdown` (categoria `CLUB`). In Soci il menu `#f_club` nella sezione Tessera (`loadMember()` aggiunge la
  voce di un club nato dopo l'apertura della pagina, se no il salvataggio lo toglierebbe). Il Riepilogo (dalla 3.12.3) tiene in alto
  le cifre di tutti e subito sotto i pulsanti TUTTI, DON BOSCO (i soci senza club) e uno per club (pattern ARIA
  tablist, `drawChoice()`/`drawTables()`) che cambiano le tabelle; per un gruppo anche le sue cifre da `club_totals`,
  le tabelle da `club_counts`. Dal 24/11/2026 il Riepilogo non ha più Entrate extra né Uscite e non legge
  `ledger_entries`: i movimenti di cassa si vedono nel Bilancio. Tolto il riquadro «Elenchi e
  stagioni chiuse»: le stagioni chiuse si aprono da Stagione, l'Elenco soci dal menu (in Soci niente pulsante) (club vuoto = Don Bosco; stesse regole,
  nomi e prezzi di `card_counts`, `preski_counts`, `pass_counts`, `course_counts`: se cambia una, cambia anche lei;
  `test_ruoli.sh` controlla che i gruppi sommati diano quelle viste e `season_totals`). Solo stagione in corso. Elenco soci: colonna `club` fra quelle iniziali e nell'Excel dopo il codice fiscale.
  Prove: `sci-club.js`, `impostazioni-sciclub.js`, `riepilogo-sciclub.js`, `elenco-soci.js`, `elenco-excel.js`,
  `supabase/test_ruoli.sh`.
- Elenco soci (`web/elenco.html`, dalla 3.7.0; dalla 3.8.0 permesso suo `elenco`, voce nel menu dopo Soci,
  nello stile dei Pagamenti): i tesserati della stagione (`card_holder()`) in ordine di tessera come numero, i
  numeri liberi fino al più alto. I nuclei (`payer_id`, come nei Pagamenti) restano uniti al posto della tessera
  più bassa, ognuno nel suo `<tbody class="nucleo">` con la fascia `th scope="rowgroup"`; il nome del capofamiglia
  non tesserato si legge con un `in()` a parte. Pagine fino a 50 persone senza spezzare un nucleo. La ricerca
  della pagina Soci (`nameKey()`) mostra il nucleo intero di chi trova. Colonne e ordine scelti nella finestra
  «Colonne» (pulsanti Su/Giù, annuncio `aria-live`) e ricordati in `localStorage` (`sciclub-elenco-colonne`,
  array ordinato; la colonna del socio è sempre la prima). Il nome porta a `index.html?socio=<id>`
  (`openFromAddress()`, solo un id valido). L'Excel dei soci, prima nel Riepilogo, si scarica da qui, tutto o
  solo il filtrato, e i pulsanti li vede solo chi ha anche `riepilogo`. Dalla 3.27.0 accanto c'è il pulsante viola
  `#btnVoxmail` (`downloadVoxmail()`, `docs/VOXMAIL.md`): sempre tutti i `members` della stagione, raggruppati per
  email in minuscolo, col capofamiglia da `householdOf` e le attività del nucleo unite con « + »; `downloadExcel()`
  senza titolo, con l'opzione `avviso` per il messaggio finale. Gli indirizzi scritti male restano fuori e sono
  nominati in un avviso `is-warning`. Prova: `elenco-voxmail.js`. Dalla 3.28.0 il file ha anche la colonna
  Sesso (`members.sex` del capofamiglia), l'Excel completo la colonna Sesso dopo Nome e le colonne a scelta la
  voce «Sesso» (`elenco-sesso.js`).
- Ricerca per numero di telefono (dalla 3.30.0): `phoneKey()`, uguale in `web/shared.js` e `ricerca/comune.js`
  (`test-ricerca.js` controlla che le due copie coincidano), dà le cifre senza `00` e senza `39` davanti, come
  `telegram_phone_key()`, oppure "" se il testo ha lettere o meno di 6 cifre (allora è un numero di tessera).
  Elenco soci (`applySearch()`) confronta le cifre di `members.phone` con «contiene», anche per il capofamiglia
  non tesserato (l'`in()` a parte legge anche `phone`); Cerca socio (`search()`) filtra sul server con
  `ilike("phone", "%cifre%")`: al 9/12/2026 4.900 telefoni su 4.902 sono salvati come sole cifre
  (`normalize_member_text()`). Il bot usa la stessa regola in `telegram_phone_search()` (CTE `numero`) e in
  `chiaveTelefono()` di `logica.js`; sotto ogni telefono il link `https://wa.me/<prefisso e numero>`
  (`telefonoConWhatsApp()`: dal 10/12/2026 «📞 numero» su una riga e sotto «🟢 WHATSAPP 🟢»). Prove: `elenco-telefono.js`, `test-reale/cerca-telefono.js`, `test-logica.mjs`,
  `test_ruoli.sh`.
- Metodo di pagamento (dalla 3.34.0, richiesta dell'11/12/2026): `members.payment_method` (`contanti`, `bonifico`,
  `pos` dalla 3.34.1, `satispay`; vincolo `members_payment_method_check`), vuota per i pagamenti registrati prima. Una colonna sola: con
  due versamenti fatti in modi diversi resta l'ultimo (lo storico degli importi non lo registra).
  - Registra soci: «Pagato con» (`f_metodo_pagamento`, in `TEXT_FIELDS`) accanto all'acconto; `save()` non salva un
    acconto più alto di quello salvato (`openedMember.paid`, 0 per un socio nuovo) senza metodo; la domanda lo riporta.
    Quando l'acconto supera quello salvato, `forgetSavedMethod()` svuota il metodo salvato (il nuovo versamento può
    essere fatto in un altro modo), ma non una scelta fatta a mano su quella scheda (`methodChosenFor`).
  - Pagamenti: `ask()` (`shared.js`) ha l'opzione `scelta`, una scelta obbligatoria fra pulsanti tondi che arriva ad
    `alSi`; «Incassa» la usa con `PAYMENT_METHODS` e `settle_household(head_id, expected, method)` salva il metodo sui
    soci con saldo sopra zero, non su chi aveva solo un credito; `method` NULL lascia il metodo com'è (pagina aperta
    prima del rilascio), un valore diverso dai quattro è rifiutato. «con Satispay», «con POS», «con bonifico» o «in contanti» (`PAID_WITH`) sotto «Già
    versato», visibile anche sul telefono, e colonna «Pagato con» in fondo all'Excel. `MEMBER_COLUMNS` legge `payment_method`.
  - Prove: `test_ruoli.sh` (vincolo e incasso), `metodo-pagamento.js`, `pagamenti-metodo.js` (1280 e 500 px),
    `pagamenti-excel.js`, `test-reale/pagamenti-metodo.js` con
    `MIGRAZIONE=supabase/migration/metodo-pagamento-2026-12-11.sql` (3.34.0) e `metodo-pos-2026-12-11.sql` (3.34.1).
- Soci delle stagioni passate (dalla 3.33.0, richiesta dell'11/12/2026: un volontario non trovava in Elenco soci chi
  Registra soci dava «già presente»).
  - Registra soci: `findDuplicates()` (stesso codice fiscale, o stessa `name_key` con la stessa data di nascita o
    senza data) legge anche `enrolled_at`; `showDuplicates()` apre la finestra bloccante `dlgDoppioni` (`showModal()`,
    fuoco sul primo pulsante) che chiede se è la stessa persona: per ogni scheda «Iscritto nella stagione in corso,
    tessera N» o «Non iscritto nella stagione in corso» e il pulsante «Apri la scheda» o «Apri la scheda e rinnova
    l'iscrizione»; «No, è un'altra persona» mette le schede in `discardedDuplicates`. Lasciando un campo
    (`checkDuplicates()`) la finestra si apre solo con cognome, nome e data di nascita scritti o con un codice fiscale
    completo; `stopIfDuplicates()` la apre comunque premendo Salva e subito prima di scrivere. Esc chiude senza
    scartare. La stagione dell'ultima iscrizione non si mostra: nessuna tabella la conserva per ogni socio
    (`member_passes` ha solo gli abbonamenti). Prove: `doppioni.js`, `risposta-persa.js`, `test-reale/rete-caduta.js`.
  - Elenco soci: se la ricerca (almeno 3 caratteri, senza parole di sole cifre) non trova iscritti, la tabella scrive
    «Nessun iscritto AAAA/AA con questa ricerca.» («… dello sci club scelto …» col filtro sci club) e, se non c'è
    nemmeno un iscritto di un altro sci club che il filtro nasconde, `updateArchive()`, dopo 300 ms senza scrivere, legge una volta
    `members` con `enrolled_at` vuoto: ogni parola in `name_key` o `tax_code` (`or()` con `ilike`, indici trigram),
    oppure il telefono con `ilike`; al massimo 5 (ne chiede 6 per dire «Ce ne sono altri»), con «Apri la scheda»
    verso `index.html?socio=<id>` solo col permesso `soci`. I pulsanti «Apri la scheda», qui e nella finestra dei
    doppioni, hanno il nome della persona nell'`aria-label` («Apri la scheda: COGNOME NOME»). La lettura è permessa dalla regola `members_select`, già
    aperta a `elenco`. Prove: `elenco-archivio.js` (1280 px col permesso `soci`, 500 px senza),
    `test-reale/elenco-archivio.js`.
- Sesso del socio (dalla 3.28.0): `members.sex`, `'M'`, `'F'` o null (vincolo `members_sex_valid`). Sono i bottoni
  M/F della scheda (`input[name=sessoCF]`), scelti a mano e mai ricavati dal codice fiscale da un trigger: un sesso
  scelto a parte permette a `taxCodeOutcome()` di accorgersi di un codice sbagliato e a `computeTaxCode()` di
  proporre quello giusto. Il 5/12/2026 una migrazione una tantum (`supabase/migration/2026-12-05-sesso.sql`, fuori
  da git) l'ha scritto dal codice fiscale per tutti i soci, archivio compreso, solo dove il codice era scritto bene e
  la sua data tornava con `birth_date`, con i trigger di `members` spenti (niente `updated_at` nuovo). Prova:
  `scheda-sesso.js`.
- Pagina Soci: testata con il nome e i pulsanti Scarica (il PDF, `scheda-COGNOME-NOME-TESSERA.pdf`) ed Elimina; quattro
  sezioni (Anagrafica, Tessera, Gite e corsi, Pagamento). Le voci del listino sono righe radio
  grandi, nell'ordine del modulo di carta del tesseramento (`prices.position`), e così i campi:
  anagrafica come le righe del modulo, numero tessera in cima alla Tessera, partenze (domenica,
  sabato) prima del corso; il PDF della scheda nello stesso ordine.
- Barre fisse (navigazione, totali della pagina Soci, strisce delle sezioni) si sganciano sotto
  560px di altezza (zoom alto).
- Logo: ovunque solo quello tondo, `web/logo-ufficiale-blu-tondo.svg` e `web/logo-ufficiale-tondo.svg`, vedi `grafica/logo/README.md`; ogni grafica lo ha sempre.
- Post social: una sola grafica, **K · Piani** (`postK`, `monthK` in `web/social-templates.js`; il
  disegno d'origine in `grafica/proposte-post-social/`), post 4:5 (`postSizes()`) e story. Le altre
  (Ritocco, Montagna, Biglietto, Calendario, Divano) e la scelta in Impostazioni sono state tolte il
  15/10/2026: la riga `style` di `social_settings` resta nel database ma non si legge più. Il testo
  resta grande: post almeno 34 px su 1080, story 44 (misurato). Il titolo è sempre alto due righe e il
  testo parte dallo stesso punto; se non ci sta, `fit()` lo abbassa fino al 92% senza spostare niente,
  poi prende lo spazio vuoto (`data-cede`: la seconda riga del titolo se non serve) e solo dopo
  abbassa tutto insieme (`--s`, `data-adatta`) fino ai corpi minimi. Il gancio ("Alzati dal divano!")
  è `social_events.hook`, scritto post per post. Gli eventi hanno Ora, Dove e Iscrizioni entro
  (`event_time`, `place`, `deadline`: `eventFacts()`); nel sottotesto il pulsante Evidenzia mette le
  parole fra asterischi (`highlight()` le disegna, `withoutSigns()` le toglie nel testo del post). Il
  form segue l'ordine del post (`FIELD_ORDER` in `social.html`). Logo in alto a sinistra e coccarda
  del corso (`courseStar()`) all'angolo basso della tessera della data, uguali in post e story.
  La foto si sposta col pulsante «Sposta la foto» (frecce, + e −: `bindMovePhoto()` in
  `social.html`) in `social_events.photo_x`, `photo_y` (0–100, vuoti = 50% 45%: `photoPos()`) e
  `photo_zoom` (100–300, vuoto = 100: `zoomPhoto()`), uguali per post e story, nelle variabili
  `--pos` e `--zoom` di foto, finestra e grigi. Senza ingrandire, una foto orizzontale nel post si
  sposta solo ai lati (object-fit: cover). La partenza sotto la data è `card_stop` (per luogo;
  vuota = la prima). «Duplica questo post» apre una copia non salvata senza giorno, scadenza, foto,
  stato «pubblicato» e testo scritto a mano. La gita può avere una nota in giallo sotto la meta
  (`subtitle`, es. «Prova gratuita con i maestri»); quota e scadenza della gita sono facoltative
  (`missingItems()` non le chiede). `photo` accetta solo data URL d'immagine (check nel database) e
  nell'`url()` del CSS si codifica tutto tranne i caratteri di un data URL. La meta della gita va su
  due righe (a capo scritti o da sola, `metaLines()`; `data-due` in `fit()`): su una riga 150 (168
  nella story), su due 104 (124); fuori dal post l'a capo diventa uno spazio (`oneRow()`).
- Dopo ogni modifica ai post, controllare post, story e calendario contro la
  versione online: nessuna informazione saliente (corso, scadenza, prezzi, partenze, telefoni) deve
  sparire o rimpicciolirsi.
- Conferme con dati di una persona: `dataTable()` in `shared.js` (anche come `dettagli` di
  `ask()`), una riga per dato, i mancanti scritti "non scritto" in rosso.

- «Caricamento…», regola di tutto il sito (3/11/2026): ogni elenco che si riempie all'apertura parte da quella
  scritta nell'HTML, mai vuoto o con «Nessun…» prima che i dati arrivino; un avviso d'errore rosso (`showToast`) cambia
  quelle ancora in attesa in «Elenco non disponibile». In più ogni richiesta al database che dura oltre 400 ms mostra l'etichetta `#caricamento`
  (`fetchWithWaiting()` in `shared.js` e `ricerca/comune.js`). `web/test-pagine.js` controlla gli elenchi: una pagina
  nuova va aggiunta lì. Dalla 3.11.0 (19/11/2026) `#caricamento` è un velo (classe `velo`): riquadro al centro col giro,
  pagina scurita e `inert` (niente clic né Tab), fuoco rimesso dov'era alla fine, tolto 150 ms dopo l'ultima richiesta
  così fra due di fila non lampeggia. Mentre si scrive in un campo (`isTyping()`: le ricerche mentre si digita) resta
  l'etichetta in alto, che non blocca. Prova: `test-browser/caricamento-velo.js`.
- Social, tipi di post (2/11/2026): Gita, Evento (i corsi, le cene, le gare e i servizi di prima: la
  stessa grafica, un tipo solo) e Weekend e settimane bianche (`kind = 'weekend'`, dal giorno `event_date`
  all'ultimo `end_date`, senza prezzi: solo luogo, dettagli essenziali e scadenza). Eventi e weekend hanno
  un colore loro, scelto in Impostazioni > Giorni e colori (`social_settings`, chiave `event_color`), e
  scelgono il giorno nello stesso calendario delle gite; il tipo non si cambia più nel form. Il rinvio è
  fatto di due spunte, «Rimandato» e «Rimandato per maltempo». L'anteprima c'è sempre, con la tessera vuota
  finché manca la data; i pulsanti per scaricare restano spenti e dicono cosa manca.
- Social, carosello (2/11/2026): accanto a Post e Story ogni gita o evento ha tre pagine 1080×1350
  (`drawCarousel()` in `social-templates.js`): la copertina col logo, il bollino nel colore del post
  (`social_events.carousel_badge`, vuoto = «Novità»; giallo se il post è blu o giallo) e la linguetta rossa «Scorri»; il post con la
  stessa linguetta; il finale fisso «Seguici», come l'outro del video della stagione, con «link in bio»
  sotto il canale WhatsApp. Il testo del post invita a seguire il canale (bio su Instagram, link breve
  su Facebook). Le campagne sponsor non hanno il carosello.
- Social, stella con una scritta (3/12/2026, v3.21.0): gite, eventi e weekend hanno il campo «Scritta della
  stella» (`social_events.star_text`, 24 caratteri al massimo; vuoto = nessuna stella). La scritta va in una
  stella come la coccarda del corso, un po' più grande, appesa all'angolo basso della tessera (`textStar()`
  in `social-templates.js`), nel colore del giorno della gita (`trip_days`) o, per eventi e weekend, nel
  colore degli eventi, con la scritta bianca o blu scuro. Va a capo su due righe al massimo e poi
  rimpicciolisce (`fit()`, `[data-stella]`); se non ci sta neanche a 20 px la pagina lo segnala. Con il corso
  le stelle sono due: quella con la scritta a sinistra della coccarda, così non copre l'ora. Vale per post,
  story e la seconda pagina del carosello; la copia di un post la tiene.
  Dalla v3.22.0 il colore si può scegliere nel post: tolta la spunta «Stesso colore della data» si accende
  il selettore, che parte dal colore della data (`social_events.star_color`, `#RRGGBB`; vuoto = quello della
  data). Un valore che non è `#RRGGBB` non si usa: la stella torna al colore della data.
- Social, quota in evidenza (3/12/2026, v3.23.0): nel campo Prezzi di gite ed eventi la spunta «Quota in evidenza
  accanto al titolo» (`social_events.price_tag`) mette i prezzi in un cartellino a destra del titolo
  (`priceTag()`), fuori dalla colonna del testo, e toglie la riga «Quota» dal testo, che così non cambia
  dimensione. «Quota» compare una volta sopra il primo prezzo senza nome; i prezzi con un nome lo scrivono.
  Dalla v3.23.1 il cartellino cerca da solo un posto libero (`placePriceTag()`, chiamata da `fit()`): parte
  all'altezza del titolo, poi scende e sale lungo il lato destro a passi di 10 px fra il fondo della tessera e le
  iscrizioni, evitando le righe vere del testo, la tessera, le stelle e la linguetta «Scorri»; se non trova posto
  rimpicciolisce (90, 80, 70 %). Solo se non c'è posto neanche così resta dov'era con `data-copre`, e la pagina
  lo dice con un avviso suo. Il colore del cartellino si sceglie nel post come quello della stella
  (`price_color`, spunta «Colore delle impostazioni»).
- Impostazioni › Giorni e colori (v3.23.0): per ogni giorno di gita, oltre al colore della gita, il colore della
  stella e quello della quota (`trip_days.star_color` e `price_color`); per eventi e weekend le voci
  `event_star_color` ed `event_price_color` di `social_settings`. Vuoti: la stella nel colore della data, la
  quota gialla. Ordine dei colori nel post: quello scelto nel post, poi le impostazioni, poi il predefinito
  (`badgeColors()` e `setBadgeColors()` in `social-templates.js`). L'avviso di poca leggibilità vale anche per
  questi colori.

### Testi

Registro professionale in tutto il sito (`web/` e `ricerca/`), deciso il 22/10/2026 («etichette
professionali e non che sembrano del parlato comune»). Lo controlla `node web/test-testi.js`.

- Istruzioni e avvisi impersonali o all'infinito: «Inserire la data di decorrenza», «Selezionare
  il ruolo», «Ricaricare la pagina». Niente seconda persona («premi», «scrivi», «hai», «tuo») né
  prima persona del sito («non riesco», «ho messo»): «Impossibile scaricare il modulo».
- Pulsanti: verbi brevi all'imperativo, come nei programmi («Salva», «Scarica i file Excel»,
  «Rimuovi»). Nelle conferme il pulsante dice l'azione («Conferma incasso», «Elimina
  definitivamente»), non «Sì, …».
- Titoli fatti di nomi: «Liste inviate nella stagione in corso», «Correzione del codice fiscale».
- Lessico: «inviare» e non «mandare», «rimuovere» e non «togliere», «registrare una gita» e non
  «segnare», «definitivamente» e non «per sempre», «L'operazione non è reversibile».
- I post dei social (`social-templates.js`) parlano al pubblico e restano fuori da queste regole.

### Accessibilità

WCAG 2.2, controllata il 23/10/2026 con Lighthouse (100 in tutte le pagine, sul computer e sul
telefono) e da `test-reale/accessibilita.js` (ogni pagina coi dati veri) e
`test-browser/accesso-accessibile.js` (la pagina di accesso).

- Una sola zona principale per pagina (`role="main"` sul contenitore del contenuto).
- Ogni campo e ogni tendina ha un nome: `<label for>`, o `aria-label` se non c'è un'etichetta che
  si vede (anche nelle righe scritte dal JS, es. «Ruolo di <email>»).
- Le colonne dei pulsanti hanno l'intestazione `<th><span class="is-sr-only">Azioni</span></th>`,
  mai `<th></th>`.
- I link dentro una frase sono sottolineati (brand.css): il blu sul testo scuro non basta.
- Testo con contrasto almeno 4,5:1 (3:1 se grande): niente `has-text-grey` di Bulma sul bianco.
- Le conferme sono `<dialog>` con `showModal()` (`ask()` in shared.js): il fuoco resta dentro,
  Esc vale come Annulla, il fuoco torna dove era.

## Provare le pagine senza login

Le pagine chiedono il login Supabase. Si prova una copia della cartella `web/` (fuori dal
repository) in cui lo script di supabase-js è sostituito da un client finto: `from()`
concatenabile con tabelle in memoria, `rpc("my_access")` che restituisce ruolo e permessi,
`auth.getSession()` con una sessione finta. `shared.js` resta quello vero. Si serve con
`python3 -m http.server` e si guarda nel browser, anche a 400px e con A+ al massimo.

Le suite Node 24 si avviano dalla radice con il comando nel [README](../README.md#sviluppo-in-locale).
La CI richiede almeno l’80% aggregato per righe, rami e funzioni dei moduli caricati
direttamente da Node (oggi `web/social-templates.js` e `supabase/functions/bot-telegram/logica.js`).
La misura esclude i test e non comprende gli script inline o valutati come stringhe.
La CI esegue anche `bash supabase/test_ruoli.sh` su PostgreSQL 16 temporaneo in Docker.
Un errore blocca la pubblicazione.

In Registra soci la griglia dell’anagrafica si adatta alla larghezza del modulo, anche quando
la barra laterale è visibile. Quando lo spazio si riduce, «Calcola» passa sotto il codice fiscale.
La prova `test-browser/codice-fiscale.js` verifica che i 16 caratteri siano leggibili con A+ al
massimo da 320 a 1440 px e che le opzioni Sesso non invadano Indirizzo nelle finestre desktop.

La prova `test-browser/famiglia.js` verifica anche la rimozione di un Jolly da 5 gite dal
capofamiglia. Se la voce famiglia salvata manca dal listino caricato nel browser, la
scheda rilegge il listino prima di calcolare il totale. Se la voce manca ancora,
l’apertura si interrompe con un avviso, così una scelta già registrata non può
essere sostituita implicitamente con «Nessuna».

Prove nel browser: `bash test-browser/esegui.sh` apre le pagine vere in Chrome headless con un
client Supabase finto (`test-browser/fake-supabase.js`) che risponde quando e come dice la prova:
servono per quello che i test node non vedono, come le risposte che arrivano in ordine sparso.
Una prova è un file `.js` che imposta `FINTO.risposta` e `FINTO.ritardo` (le funzioni del database,
`sb.rpc`, rispondono con `FINTO.rpc[nome]` e hanno `.range()`), usa la pagina e scrive
l'esito nel titolo (`RISULTATO nome=ok nome=NO(perché)`); si aggiunge all'elenco in `esegui.sh`,
con la larghezza della finestra se conta (Impostazioni gira a 1280 e a 500 px, il minimo di Chrome
headless: tabella sul computer, schede sul telefono).
Le lancia anche il deploy. Per un bug: prima la prova che fallisce, poi la correzione.
Il client finto sa anche rispondere con un errore (`FINTO.errore`), fare l'accesso
(`FINTO.email`, `FINTO.auth`) e mandare eventi del realtime (`FINTO.realtime`).

Prove sulla copia del database vero (dal 23/10/2026): `bash test-reale/avvia.sh [prova.js]`.
Servono docker e una copia della produzione in `supabase/migration/copia-test/` (dati personali:
fuori da git; i due comandi per farla sono in cima a `avvia.sh`). Postgres 17 con la copia,
PostgREST vero davanti e `servi.py` che fa da Supabase sullo stesso indirizzo: la pagina usa
supabase-js vero, con filtri, rpc e RLS veri, e un account per ruolo. Una prova dice in testa
`// PAGINA:`, `// RUOLO:` e se serve `// LARGHEZZA:`; un `.sql` accanto (stesso nome) prepara i
dati sulla copia e dà `window.EXPECTED`, quello che la pagina deve mostrare calcolato dal database.
`MIGRAZIONE=file.sql` applica alla copia, in una transazione, le istruzioni nuove di un rilascio non ancora in
produzione: le pagine si provano con lo schema nuovo e la migrazione stessa si prova sui dati veri.
Chrome va a tempo reale (`chrome.js`). `TIENI=1` lascia tutto acceso per guardare a mano;
`FOTO=cartella` fotografa ogni pagina a 1280 e 500 px e segnala errori JavaScript e tabelle che
escono dallo schermo (le foto hanno dati veri: tenerle fuori da git). Con `TIENI=1` ogni pagina
ha anche la copia `entra-<pagina>.html` col superadmin già entrato: si apre in Chrome o la si passa
a Lighthouse. Una prova con più pagine in `// PAGINA:` (es. `accessibilita.js`) gira su ognuna. Non
le lancia il deploy.

## Regole decise con il direttivo (30/09/2026)

- Assicurazioni, in ordine di copertura: Base 35 €, Neve Plus 50 €, Global Sport 65 €. Dal 14/10/2026:
  Global Neve Base 20 € e Global Neve Sport 45 €, a parte dalla quota della tessera; la Neve Plus
  non c'è più; il direttivo ha la Sport pagata dal club.
- Tessera → assicurazione: ORDINARIA NEVE BASE e SCONTATA NEVE BASE (nati prima del 1947) → Base;
  ORDINARIA NEVE PLUS → Plus; ORDINARIA GLOBAL SPORT e DIRETTIVO → Sport;
  SOLO TESSERA / SCONTATA NO ASSICURAZIONE → in nessuna lista.
- Presciistica (dal 5/11/2026): la voce «CORSO PRESCIISTICA» da 70 € comprende tessera e quota CONI
  (scheda di carta, `legacy/dati26/1TESSERAMENTO Scheda e Ricevuta.pdf`); l'assicurazione è un campo
  del socio, `members.preski_insurance`: nessuna (70 €), Base (90 €) o Sport (115 €). Nella pagina
  Soci la Base è proposta e si può togliere o cambiare. Il campo è esclusivo con tessera e
  agevolazione (vincolo `members_preski_insurance_alone`): sarebbero doppioni. Con questa voce
  `member_insurance()` dà solo quel campo, quindi chi l'ha tolta non entra nelle liste.
  `preski_price()` e `preski_label()` danno prezzo e nome con l'assicurazione per `preski_counts`,
  `close_season()`, Riepilogo e ricerca. I totali già fatti pagare non sono stati toccati: chi ha
  pagato 120 € con la vecchia voce Total Sport (75 + 45, ora spenta) li tiene.
- Agevolazioni famiglia (dal 21/10/2026): al posto della tessera (vincolo
  `members_card_or_family`), le sceglie il capofamiglia e coprono lui e i familiari a carico.
  `prices.people` dal nome («3 PERSONE», trigger `fill_family_people`), `prices.insurance` anche
  per FAMIGLIA, `card_price()` = quota + persone × assicurazione (3 persone Base 50 + 3×20 = 110).
  `member_insurance(m)` dà l'assicurazione di un socio (presciistica, tessera, agevolazione sua o
  del capofamiglia) per le liste; `card_holder(m)` dice chi è tesserato (Riepilogo, Gite,
  `admin_summary`). `card_counts` e `close_season()` contano le agevolazioni e, dall'11/11/2026,
  anche la tessera compresa nella presciistica col suo tipo (`preski_card()`: l'ordinaria della
  sua assicurazione, o la solo tessera); `preski_counts` ha una riga per voce col solo prezzo della
  presciistica (`preski_course_price()`: voce meno la quota della tessera). Il totale non cambia. In Soci (`cover()`) la tessera è
  obbligatoria solo per chi non è coperto; il nucleo si conta e un familiare oltre le persone
  dell'agevolazione deve avere la tessera; chi è coperto dall'agevolazione ha la presciistica
  «solo corso» (CORSO PRESCIISTICA - FAMIGLIA, 50 €, `prices.course_only`).
- Famiglia in Registra soci (dalla 3.48.0, 2/1/2027): la risposta a «Come si tessera?» (radio `chiPaga`: vuoto, `capo`,
  `familiare`) non si salva, si ricava da `family_discount` e `payer_id`. `updateCover()` mostra il gruppo che serve e
  sempre quello in cui il socio ha già una scelta: nascosto resterebbe nel totale. `registerDependant()` apre la scheda di
  un familiare con `COPIED_FIELDS` del capofamiglia; `openDuplicate()` tiene il collegamento con chi si rinnova
  dall'archivio; `familyProgress()` conta i registrati. Barra e conferma sommano `relatives()`, il nucleo anche visto da un
  figlio (`householdHead.altri`). Prova: `test-browser/registra-famiglia.js`.
- «Incassa una parte» (dalla 3.48.0): `collect_part(head_id, member_id, amount, expected, method)` somma la cifra al versato di
  chi paga e non tocca mai il totale; stessi blocchi di `settle_household()` e cifra non oltre il residuo del nucleo. Versato
  tutto, le quote si pareggiano. Un saldo negativo di un solo socio non è un credito: conta quello del nucleo
  (`households`). Prove: `test_ruoli.sh` (nucleo PARTE, con i numeri del Riepilogo), `test-browser/pagamenti-parte.js`.
- Ricerca di chi paga (dalla 3.38, 23/12/2026): `searchHeads()` in `web/index.html` propone solo gli iscritti
  della stagione con un'agevolazione famiglia che ha ancora posti (persone meno capofamiglia e familiari a
  carico senza tessera loro, senza contare il socio aperto). La ricerca in alto resta su tutto l'archivio. Il
  controllo è solo nella pagina, il database non lo impone. Prova: `test-browser/pagante-iscritto.js`.
- Familiare senza assicurazione (dalla 3.37, 21/12/2026: nucleo di 3 con 2 assicurati, 90 € invece di
  110 €): il trigger `family_insurance_refund` su `members` toglie dal totale del capofamiglia il prezzo
  dell'assicurazione della sua agevolazione quando un familiare a carico senza tessera sua ha
  `no_insurance`, e lo rimette quando non lo è più (spunta tolta, tessera sua, altro capofamiglia,
  cancellato). Salta il totale scritto a mano (`total_manual`) e il capofamiglia fuori stagione
  (chiusura e «Togli dalla stagione»). Il motivo finisce in `member_amount_changes`. Prove in
  `supabase/test_ruoli.sh` (nucleo VERDI) e `test-browser/senza-assicurazione.js`.
- «Da assicurare» (dal 21/10/2026) è a pagine di 25, una per tipo; il titolo del gruppo dice
  quanti sono senza codice fiscale. Dopo Salva si resta sulla pagina; un codice fiscale scritto e
  non salvato si chiede prima di cambiare pagina. Excel e «Segna come assicurati» prendono tutti i
  selezionati, anche quelli delle altre pagine.
- Riepilogo in cima (dalla 3.9.0): Soci tesserati, Assicurati, Da assicurare (rosso finché ce n'è uno, con quanti
  sono senza codice fiscale) e Senza assicurazione, da `insurance_summary()`. Solo numeri: chi ha soltanto
  `polizze` non legge `members`. Conta fra i tesserati (`card_holder()`), quindi tesserati = assicurati + da
  assicurare + senza assicurazione; «Da assicurare» coincide con `insurance_members()` (lo verifica
  `test-reale/assicurazione-riepilogo.js`). Si rilegge con `load()`, anche dopo un invio o un annullamento.
- «Da assicurare» (dall'11/11/2026): ogni socio con il codice fiscale ha la casella «Assicura»,
  accesa di default; spenta, il socio resta fuori da Excel e invio e rimane da assicurare. «Tutti»
  nel titolo del gruppo vale per l'intero tipo. La scelta non si salva (dopo un invio o ricaricando
  si riparte da tutti) e, cambiata dopo lo scarico, annulla lo scarico. Chi ha un importo da
  saldare resta selezionato ma la riga è rossa, con l'importo: è il debito del nucleo, come in
  Pagamenti (`insurance_members().debt`, da `member_debt()` sulla vista `households`; il familiare
  a carico segue il capofamiglia). L'esclusione fino al saldo del 7/11 (`members.insurance_hold`,
  `set_insurance_hold()`) è stata tolta.
- Fogli Excel per l'assicurazione (tracciato del 12/11/2026, uguale per ogni tipo): Nr. (numero
  progressivo della riga), Decorrenza, Polizza, Cognome, Nome, Luogo di nascita (solo il comune), Data di nascita, Codice fiscale,
  Sci club («DON BOSCO ASTI»), Numero lista; tutte le celle centrate, carattere 14. Si scrivono in `excelList()`
  di `assicurazione.html`; le liste già inviate si riscaricano con `insurance_list_members()`.
- Lo scarico dell'Excel è un'anteprima. Il socio diventa assicurato solo con «Segna come
  assicurati»: lì si registrano decorrenza e numero di lista, progressivo per tipo e per stagione.
  Dal 12/11/2026 la decorrenza proposta è domani (la copertura parte dal giorno dopo l'invio) e lo
  scarico apre subito la stessa conferma del pulsante, con un punto per lista (tipo, numero, quanti
  soci) e la decorrenza; con Annulla il pulsante resta per confermare più tardi. L'invio si può
  annullare e una lista inviata si può riscaricare uguale.
- Numero tessera proposto (`next_card_number()`, dal 12/11/2026): il primo numero libero da
  `card_gaps_from` (Impostazioni) in su, anche se più avanti ci sono tessere chieste fuori
  sequenza (es. 100 e 101): con 21-58 date la proposta è 59. Sotto `card_gaps_from` restano i posti
  del direttivo e della famiglia, mai proposti. Nel modulo un numero già dato a un altro socio
  diventa rosso mentre si scrive (`showDuplicateCard()` in `index.html`); il doppione lo ferma
  comunque il vincolo `members_card_number_key`.
- Stampe: fogli corsisti, abbonamenti 5 gite e SEMPRE jolly, divisi per partenza, in ordine
  alfabetico: un pulsante per sabato, domenica e martedì, ognuno con fino a tre file Excel.
  Dalla 3.10.0 (19/11/2026) ogni file del sabato e della domenica comincia con il foglio «Tutti»
  (`allGroup()` in `web/stampe.js`): tutti i soci del file con la colonna Partenza, vuota per chi non
  l'ha. La partenza non è obbligatoria e chi non l'aveva stava solo nell'ultima linguetta «Senza
  partenza», che aprendo il file non si vede: sembrava che cinque corsisti su sei mancassero. Chi ha
  spuntato due partenze («ASTI, FELIZZANO», `selectedDepartures()` in `index.html`) sta nel foglio di
  ognuna (`departureList()`). Sotto ogni pulsante l'anteprima di quanti soci ci saranno in ogni file
  (`previewParts()`, persone e non righe: `sheetPeople()`), letta all'apertura e a ogni scarico;
  `test-reale/stampe-fogli.js` la confronta col database.
- Contenuto dei fogli (dalla 3.39, 24/12/2026): colonne, ordine dei soci e gruppi stanno in `print_sheets`,
  una riga per i corsisti e una per abbonamenti e jolly. Si cambia in Gestione › Fogli pullman (`web/fogli.html`,
  permesso `gestione`); le Stampe la rileggono a ogni scarico (`readConfigs()`) e senza non generano file. Una colonna
  nuova va in `SHEET_FIELDS` (`web/stampe.js`) e nel vincolo `print_sheets_valid`. Le note si leggono dal database solo
  se un foglio le mostra. Dalla 3.40 i gruppi sono livelli in ordine (`group_by`: partenza, corso, età): un livello nuovo
  va in `SHEET_GROUPS` e nello stesso vincolo. `by_course` serve solo alle pagine della 3.39 ancora aperte: da togliere. Prove: `web/test-stampe.js`, `test-browser/stampe-campi.js`, `test-browser/fogli.js`.
- Partenza del pullman nell'Elenco soci (dalla 3.46.0): colonne «Partenza domenica» e «Partenza sabato» e filtro
  `#filtroPartenza`, coi luoghi che almeno un socio ha e «Senza partenza». `placesOf()` legge `sunday_departure` e
  `saturday_departure` (luoghi separati da virgole, «NO» vale vuoto), che `season_members` ha in fondo. Seguono il filtro le
  cifre in alto e «Scarica quello che vedi»; le due colonne sono anche nell'Excel completo.
- Profilo personale (dalla 3.47.0): la matita accanto al nome (`.voce-profilo`, dalla 3.47.1) chiama `openMyProfile()`
  (`web/shared.js`); la barra mostra `userName()`, nome e cognome da `my_access()` o l'email. Nome,
  cognome e sci club stanno in `profiles` e si scrivono solo con `set_my_profile()`: una policy di update sulla propria riga
  lascerebbe cambiare anche il ruolo. `myProfile()` li legge; salvati, la pagina riceve l'evento `profilo`. Firmano il
  sollecito dei Pagamenti (`reminderLink()`). Prove: `test-browser/profilo-utente.js`, `pagamenti-solleciti.js`.
- Elenco soci e «Indietro» (dalla 3.39): ricerca, sci club, partenza, pagina e punto della pagina stanno in `history.state`, non
  nell'indirizzo; dal menu si riparte dall'inizio. Prova: `test-browser/elenco-indietro.js`.
- Corsi: ogni socio sceglie se fare il corso di sabato o di domenica (voce nuova nel database e nel
  form Soci), indipendentemente dal tipo di corso.
- Secondo abbonamento: dal telefono "Nuovo abbonamento · pagato / da pagare" per tutti; nel form
  Soci la casella "già pagato" sulla riga aggiunta somma il prezzo all'acconto.
- Rimborso: riduce il pagato del socio. Lo possono fare tesoriere e admin, con lo storico delle modifiche.
- Totale manuale: segnato come manuale, il form non lo ricalcola più.
- Totale di un socio già salvato (22/10): non segue i prezzi nuovi del listino, quello fatto pagare
  vale. Cambiando una voce cambia solo la differenza, coi prezzi di oggi (`computedTotal()` in Soci).
- Codici fiscali dai fogli di dati26 (`legacy/dati26/`): si correggono su tutte le righe della persona, anche quelle
  vecchie. Prima un controllo che non scrive niente, poi il backup, poi la correzione.
  Se il CF dei fogli è diverso da quello del database vince quello dei fogli; i CF dei fogli si
  scrivono tutti anche se il controllo segnala qualcosa, e i dubbi vanno in un file di warning.
  Abbinamento: cognome + nome + data di nascita; senza data valida, cognome + nome solo se nel
  database c'è una sola persona con quel nome. Omonimi e non trovati: solo nel file di warning,
  nessun socio nuovo.
- Stampe: un pulsante "sabato e domenica" (partenze non distinte per giorno: chi ha due partenze
  diverse compare in tutti e due i gruppi) più il martedì; jolly sempre.
- Assicurazione: senza codice fiscale non si assicura: il socio non entra nel foglio e non risulta
  assicurato; la pagina lo elenca a parte in rosso. "Segna come inviata" con il permesso polizze;
  si annulla solo l'ultima lista di ogni tipo. La colonna policy_number si toglie (backup prima).
- Modifica di totale e pagato (rimborsi) da Pagamenti, tesoriere e admin, con il motivo obbligatorio;
  storico scritto dal database. Nel form Soci casella "Totale manuale".
- Excel della situazione dei pagamenti (dalla 3.29.0): pulsante «Scarica la situazione (Excel)» in Pagamenti
  (`downloadSituation()` in `admin.html`), per chi apre la pagina (permesso `pagamenti`). Scarica i nuclei mostrati
  (`shownHouseholds()`: stessa ricerca e stesso ordine della pagina, e segue «Solo nuclei da incassare o a credito»),
  una riga per socio; «Da incassare dal nucleo» sta solo sulla riga del capofamiglia, così la somma della colonna non
  conta due volte lo stesso nucleo. Gli importi sono numeri con il formato in euro, dato dal terzo elemento delle
  colonne di `downloadExcel()` (sotto zero si legge «a credito»). Titolo con stagione, filtro, ricerca, data e totali.
  Prova: `pagamenti-excel.js`.
