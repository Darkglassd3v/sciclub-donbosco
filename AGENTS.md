# Sci Club Don Bosco

Leggere `PROJECT-CONTEXT.md`, `TODO.md` e `docs/SVILUPPO.md` prima di intervenire.
Inserire le nuove richieste in cima alla sezione «Richieste nuove» di `TODO.md`.

## Progetto

- Il gestionale è in `web/`, la ricerca mobile in `ricerca/`, lo schema e il bot in `supabase/`.
  Conservare `legacy/` come riferimento. Le pagine statiche non richiedono build.
- Usare italiano per interfaccia, commenti e variabili JavaScript, inglese per il database.
- Privilegiare la leggibilità per i volontari. Usare misure in rem, verificare A+ al massimo
  e la vista mobile. Per le conferme usare `ask()` o `<dialog class="finestra">`.
- Riutilizzare i moduli condivisi. Aggiornare le versioni degli URL degli script quando
  una pagina dipende da codice nuovo. Mantenere `supabase/schema.sql` riapplicabile.
- Mettere la sicurezza prima delle prestazioni: i dati sono personali e sensibili, li legge solo chi è
  registrato e ha il permesso. Nessuna ottimizzazione scavalca un controllo (`docs/SVILUPPO.md`).
- Usare dati fittizi nelle prove. Tenere credenziali, backup e dati personali fuori da Git.

## Autorizzazioni degli strumenti

- Prima di proporre una regola di autorizzazione, verificarne la riutilizzabilità per operazioni
  simili future e limitarla alla capacità necessaria. Evitare regole legate a file temporanei,
  percorsi variabili, redirezioni o singoli comandi completi quando esiste un prefisso stabile.
- Riutilizzare le regole già approvate. Se serve un consenso valido per una sola esecuzione,
  spiegare il motivo; non aggirare i controlli della sandbox o del browser.

## Verifiche e rilascio

- Seguire TDD con `ecc:tdd-workflow`. Confermare il motivo del RED prima della modifica.
  Eseguire i controlli del [README](README.md#sviluppo-in-locale) e indicare i limiti della coverage.
- Commit locali liberi, limitati ai file toccati; prima di ogni push `git status`, `code-review`
  e il sì dell'utente. Preservare le modifiche estranee.
- Per lo sviluppo versionato usare `github-release` e seguire `docs/SVILUPPO.md`.
  Rispettare il perimetro autorizzato per push, PR, merge e pubblicazione.
