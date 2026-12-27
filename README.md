# Sci Club Don Bosco — gestionale soci

Gestione iscrizioni, pagamenti e riepilogo stagionale dello Sci Club Don Bosco.

Nel repository convivono due versioni: quella in uso e quella di prima.

| | Versione 3.x (`web/` + `ricerca/` + `supabase/`) | Versione 1.x (`legacy/`) |
|---|---|---|
| Database | Supabase (PostgreSQL) | Google Sheet |
| Pagine | HTML statico su GitHub Pages | Web app Google Apps Script |
| Stato | in uso (dalla stagione 2026/27) | solo riferimento |

Lo sviluppo parte da `main` su `release/v<versione>`. Le correzioni urgenti partono
dal tag interessato su `hotfix/v<nuova-versione>`. Dopo il merge della PR su `main`,
il tag `v<versione>` avvia la pubblicazione su GitHub Pages.

## Struttura

```
web/           il gestionale: iscrizioni, pagamenti, riepilogo, bilancio, social, gestione
ricerca/       sito separato per telefono: ricerca soci e abbonamenti gite
supabase/      schema del database, verifiche, script e generatore della migrazione
grafica/       la grafica in uso e le proposte: logo (grafica/logo/), post social,
               cartello e QR del canale WhatsApp, scheda di tesseramento
legacy/        la versione 1.x su Apps Script, lasciata come riferimento, e i dati
               storici (original_data/, new_structure/, dati26/: fuori da git)
docs/          documentazione, incluse le linee guida del marchio
```

Niente build: sono file HTML e JavaScript serviti così come sono. I colori e le
misure stanno in `web/brand.css`, che nasce da
[docs/brand-guidelines.md](docs/brand-guidelines.md).

## Le pagine

| Pagina | A cosa serve |
|---|---|
| `web/index.html` | Soci: anagrafica e iscrizione, capofamiglia, scheda in PDF (Stampa), eliminazione dei doppioni |
| `web/admin.html` | incassi: un pulsante per nucleo familiare, rimborsi e modifiche degli importi con lo storico |
| `web/riepilogo.html` | riepilogo della stagione: soci, incassato, da incassare, conteggi |
| `web/bilancio.html` | bilancio: saldo della banca, movimenti, entrate e uscite della stagione |
| `web/stampe.html` | fogli Excel di corsisti e abbonamenti per sabato e domenica e per il martedì, divisi per partenza |
| `web/assicurazione.html` | liste per l'assicurazione (Base, Plus, Sport): scarica l'Excel, segna come inviata |
| `web/impostazioni.html` | listino (con l'assicurazione di ogni tessera) e luoghi di partenza |
| `web/utenti.html` | account dei volontari e il loro ruolo |
| `web/stagione.html` | amministrazione: resoconto (incasso corsi, incasso totale, tesserati) e chiusura della stagione (solo superadmin) |
| `web/gestione.html` | solo superadmin, scheda "Ruoli e permessi" di Gestione (con Amministrazione, Utenti e Impostazioni): chi fa cosa, e "Visualizza come" per guardare il sito con gli occhi di un altro ruolo |
| `web/bot.html` | solo superadmin, scheda "Bot Telegram" di Gestione: numeri e chat abilitati al bot Telegram, aggiunta e revoca, ultime 50 domande (`docs/TELEGRAM.md`) |
| `web/social.html` | post per Instagram e Facebook (grafica "Skipass"), calendario del mese, copertina, campagne degli sponsor: anteprima, PNG e testo da incollare |
| `web/social-contatti.html` | solo un rimando a `social.html#contatti`: la rubrica dei contatti ora sta in Social > Impostazioni > Contatti |
| `ricerca/index.html` | sito a parte: si cerca un socio, con i pulsanti per chiamarlo o scrivergli su WhatsApp |
| `ricerca/gite.html` | abbonamenti a viaggi: chi ne ha uno, quante gite ha ancora, e si scalano da qui; ai tesserati senza abbonamento se ne assegna uno, pagato o da pagare, anche senza linea |

Il pannello pagamenti fa una cosa sola: portare a zero il saldo di una famiglia.
Le quote, la polizza e la tessera si scrivono dove si fa l'iscrizione, nella
pagina Soci.

Le due pagine di `ricerca/` sono pensate per il telefono e restano separate fra
loro: una serve a trovare e chiamare un socio, l'altra a scalare le gite. Non
si mescolano.

Il link da dare a tutti è uno solo, la radice del sito: dopo l'accesso ognuno
arriva sulla pagina del suo ruolo (ruoli e permessi in
[docs/ACCOUNT.md](docs/ACCOUNT.md)).

## Abbonamenti a viaggi

Il listino vende abbonamenti da 5 viaggi per sabato, domenica, martedì o jolly
(jolly = qualsiasi giorno). Quante gite comprende e per che giorno vale sono
colonne del listino (`prices.trips`, `prices.day`), riempite dal nome
dell'opzione la prima volta che si lancia lo schema.

Su `ricerca/gite.html` si filtra per giorno — chiedendo un giorno preciso
compaiono anche i jolly, che valgono lo stesso — si cerca per cognome, e ogni
abbonamento mostra il suo conto: **3/5 — LIBERE 2**.

Per scalare c'è un solo pulsante: **＋ Registra una gita**. Un tocco, una gita, con
la data del giorno in cui si preme. Niente data da scegliere e niente numero di
persone da indicare: chi lo usa è sul pullman alle sette del mattino, e se
salgono in due si preme due volte. La data serve solo a ritrovare una
registrazione sbagliata, non a raccontare la stagione.

Ogni pressione è una riga in `trip_uses` e si annulla da «Gite fatte». Il
controllo sul residuo sta nella funzione `use_trip()` sul database, non nella
pagina: due telefoni che segnano la stessa gita non possono portare il
contatore sotto zero.

Sul pullman la linea va e viene, quindi premere non aspetta il database: la
gita entra in una coda, il conteggio a schermo si aggiorna subito e l'invio va
avanti per conto suo, riprovando con attese crescenti e appena la linea torna.
La coda sta in `localStorage`, quindi sopravvive alla ricarica e alla chiusura
del browser: le gite segnate senza campo partono alla riapertura. Una riga in
cima dice quante ne restano da inviare, e finché sono lì si annullano da «Gite
fatte» senza toccare il database.

L'id di ogni pressione nasce col tocco, non col tentativo
(`trip_uses.client_id`, con vincolo unico): il ritentativo ripete sempre lo
stesso id, quindi una richiesta arrivata al database la cui risposta si è
persa non diventa una seconda gita. Un rifiuto del database — abbonamento
esaurito — invece non si ritenta: quella gita esce dalla coda con un avviso
che dice di chi si tratta, così non blocca quelle dietro.

La pagina va però aperta almeno una volta con la linea: l'elenco degli
abbonamenti non è in cache, quindi aprendola da zero senza campo non si vede
nessuna scheda. Le gite già in coda partono lo stesso.

L'accesso richiede un utente Supabase: senza login né il gestionale né il sito
di ricerca mostrano qualcosa.

## Chiudere la stagione

A settembre, prima di aprire le iscrizioni nuove, si va su `web/stagione.html`
e si chiude l'anno. Le anagrafiche restano; tesseramento, pagamenti, partenze,
nuclei familiari, note e data di iscrizione vengono prima riepilogati in
`season_history` (i cinque totali della stagione) e `season_breakdown` (i
conteggi per tipologia) e poi azzerati — a differenza dell'anagrafica, che non
viene mai duplicata: resta la stessa riga in `members`, anno dopo anno. Le
gite già registrate restano: portano con sé la stagione in cui sono state
fatte, e a ripartire da zero sono solo i contatori dell'anno nuovo. Serve
scrivere a mano la frase `CHIUDI STAGIONE`: non basta un clic. Ogni stagione
chiusa ha un pulsante Dettaglio che mostra i conteggi per tipologia di
quell'anno.

La stagione in corso non cambia da sola il 1° settembre: resta aperta finché
non la si chiude qui, poi diventa quella dell'anno dopo. Fino alla chiusura
Riepilogo, Bilancio, gite e movimenti restano sulla stagione vecchia, anche a
ottobre; dopo la chiusura, anche fatta a giugno, vanno tutti sulla nuova.

Il listino prezzi e i luoghi di partenza non vengono toccati: se cambiano le
quote, si aggiornano da Supabase.


## Da dove partire

| Serve | Documento |
|---|---|
| Creare gli account (Supabase, GitHub, utenti del direttivo) | [docs/ACCOUNT.md](docs/ACCOUNT.md) |
| Spiegare ai volontari come si iscrive un socio | [docs/GUIDA_VOLONTARI.md](docs/GUIDA_VOLONTARI.md) |
| Preparare le iscrizioni di massa | [docs/ISCRIZIONI.md](docs/ISCRIZIONI.md) |
| Lavorare sul codice: regole, rilascio, database | [docs/SVILUPPO.md](docs/SVILUPPO.md) |
| Leggere i dati se il sito non funziona, backup | [docs/BACKUP.md](docs/BACKUP.md) |
| Cosa c'è da fare | [TODO.md](TODO.md) |

## Sviluppo in locale

```bash
python3 -m http.server 8000 --bind 127.0.0.1 --directory web     # gestionale, su /login.html
python3 -m http.server 8001 --bind 127.0.0.1 --directory ricerca # sito di ricerca
# Suite Node 24 con le stesse soglie della CI, dalla radice del repository
node --experimental-test-coverage --test-coverage-exclude='**/test-*' --test-coverage-lines=80 --test-coverage-branches=80 --test-coverage-functions=80 --test web/test-*.js ricerca/test-ricerca.js supabase/functions/bot-telegram/test-logica.mjs
bash test-browser/esegui.sh               # le pagine vere in Chrome, con un Supabase finto
./supabase/test_ruoli.sh                  # controlla ruoli, RLS e trigger (serve docker)
```

Non c'è nessuno step di build: le pagine sono HTML e JavaScript serviti così come sono.

### Librerie copiate nel sito

Le librerie esterne che il sito usa senza CDN sono copiate in `web/vendor/`, con la versione nel
nome del file; le versioni in uso sono in [librerie.toml](librerie.toml), una sezione per file.
Per aggiornarne una:

```bash
python3 strumenti/aggiorna-libreria.py codice-fiscale-utils          # ultima versione su npm
python3 strumenti/aggiorna-libreria.py codice-fiscale-utils 3.1.4    # versione precisa
bash test-browser/esegui.sh                                          # poi le prove, il diff e il commit
```

Lo script verifica l'impronta del pacchetto dichiarata da npm, sostituisce il file e le licenze,
aggiorna le pagine che lo caricano e la versione in `librerie.toml`.

- **Codice fiscale e comuni** (pagine Soci e Assicurazione): `@marketto/codice-fiscale-utils`,
  `@marketto/belfiore-connector-embedded`, `@marketto/belfiore-connector` e
  `@marketto/diacritic-remover` di Marco Ricupero (licenza MIT), con `dayjs` (MIT). Calcolano e
  controllano il codice fiscale e danno l'elenco ufficiale di comuni e stati esteri, con le date in
  cui sono esistiti, per i suggerimenti della Città di nascita. I dati dei luoghi sono di Agenzia
  delle Entrate e Ministero dell'Interno (CC BY 4.0) e ISTAT (CC BY 3.0); le licenze sono accanto
  ai file in `web/vendor/`.
Il workflow di GitHub Pages pubblica `web/` alla radice e `ricerca/` sotto `/ricerca/`.
`web/link/` è la pagina pubblica con i link del club (`/link/`), senza accesso né script.
Le pagine si linkano come online (il login sta alla radice, `ricerca/` sotto): per
provarle insieme si serve una cartella con `web/` alla radice e `ricerca/` dentro.

## Dati personali

> Il repository è **pubblico**. Il database contiene anagrafiche reali di soci — nome,
> indirizzo, telefono, codice fiscale, anche di minori.
>
> I fogli Excel di partenza e i file generati in `supabase/migration/` sono esclusi da git
> tramite `.gitignore` e vanno tenuti solo in locale o su Drive. Non vanno committati mai,
> nemmeno temporaneamente: resterebbero nella cronologia git anche dopo essere stati
> cancellati.
>
> La chiave `anon` in `web/config.js` è invece pubblica per definizione: da sola non dà
> accesso a nulla, perché le policy RLS richiedono un utente autenticato. La chiave
> `service_role` non va mai messa nelle pagine.
