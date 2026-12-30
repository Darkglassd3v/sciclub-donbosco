## Come si lavora qui

- Prima la sicurezza, poi le prestazioni: i dati sono personali e sensibili, li legge solo chi è
  registrato e ha il permesso. Nessuna ottimizzazione scavalca un controllo (`docs/SVILUPPO.md`).
- Prima leggere `PROJECT-CONTEXT.md` (breve) e `TODO.md` (cosa fare);
  regole, rilascio e database in `docs/SVILUPPO.md`.
- Rami, versioni e rilasci seguono `docs/SVILUPPO.md` (ramo
  `release/v<versione>` creato da `main`, PR verso `main` con CI verde, merge senza squash, tag
  `v<versione>` su `main`). Commit locali liberi, limitati ai file toccati
  (`git commit -- file...`); prima di ogni push `git status`, `code-review` e il sì dell'utente.
- Richieste nuove in **cima** a `TODO.md`, sezione "Richieste nuove", non in fondo.
- "Riprendi il lavoro in cima a TODO.md": implementare la prima voce di "Richieste nuove"
  (modifiche, comandi, verifica, resoconto di cosa è fatto e cosa no).
- Interfaccia, commenti e variabili JS in italiano; nomi database in inglese.
- Campagne Meta (Facebook e Instagram): prima leggere `docs/META-ADS.md` (esperienze reali
  raccolte nei forum, posizionamenti da escludere, età, divisione Facebook/Instagram) e
  aggiungerci ciò che si scopre di utile.

## graphify

Progetto ha knowledge graph in graphify-out/ con god nodes, struttura community e relazioni cross-file.

Rules:
- Per relazioni tra file e funzioni usare `graphify query "<question>"` se graphify-out/graph.json esiste, `graphify path "<A>" "<B>"` per il legame tra due elementi, `graphify explain "<concept>"` per un concetto. Restituiscono subgraph mirato, molto più piccolo di GRAPH_REPORT.md o grep grezzo.
- Se graphify-out/wiki/index.md esiste, usarlo per navigazione ampia invece di browsing sorgente diretto.
- Leggi graphify-out/GRAPH_REPORT.md solo per review architettura ampia o quando query/path/explain non bastano.
- Dopo modifiche codice, `graphify update .` per aggiornare graph (solo AST, zero costo API).
- graphify non vede funzioni scritte dentro script pagine HTML (es. `web/index.html`, `web/social.html`): cercare direttamente nei file.