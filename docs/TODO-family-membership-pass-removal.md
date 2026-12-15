# TODO — perdita tesseramento familiare alla rimozione abbonamento

## Incidente (15 dicembre 2026)
Caso anonimizzato: nucleo di tre soci, tessera famiglia senza assicurazione (50 EUR), Jolly 5 viaggi (100 EUR). Rimuovendo il Jolly il tesseramento è scomparso secondo l'operatore, anche dall'elenco soci registrati, mentre il totale è rimasto 50 EUR. Reinserendo la tessera il totale è salito a 100 EUR. Storico DB conferma 150 → 50 → 100 EUR; versato finale 50 EUR. Correzione puntuale già eseguita in produzione: total=50, paid=50, balance=0. Nessuna modifica ulteriore ai dati necessaria per questo incidente. Non inserire dati personali nel repository pubblico.

## Evidenze e ipotesi
- `web/index.html` circa righe 604–608: il change della tessera individuale azzera sempre la famiglia. Verificare se viene effettivamente invocato durante il flusso; non è dimostrato.
- `drawPasses()` circa 819–825: Rimuovi modifica passesToRemove, ridisegna e ricalcola; non azzera direttamente la famiglia.
- `selectByName()` circa 1760: reset ai default e ricerca per nome; verificare voci mancanti, listino e stato iniziale.
- `computedTotal()` circa 1107: totale storico + delta listino. Se la tessera manca già al caricamento ma il totale la include, il reinserimento aggiunge 50 EUR. Se invece sparisse dopo il baseline, il delta dovrebbe includere anche la tessera: verificare timing, versione frontend e percorso effettivo.
- `write()` circa 2091–2173: riscrive tutta la scheda (family_discount incluso), poi modifica member_passes con richieste separate. Rischio di perdita implicita di campi e salvataggi parziali.
- Trigger live `sync_pass_type()` aggiorna soltanto pass_type; non cancella direttamente family_discount. Verificare altri percorsi, filtri elenco soci, enrolled_at e log disponibili. Lo storico importi non prova quando family_discount è diventato NULL.

## TODO
- [ ] Riprodurre su ambiente di test con tre soci collegati, tessera famiglia e Jolly; verificare anche versione effettivamente distribuita e percorso usato dall'operatore.
- [ ] Tracciare family_discount, card_type, baseline listino, total e payload prima/dopo caricamento, rimozione e salvataggio.
- [ ] Verificare elenco soci registrati e copertura dei familiari prima/dopo.
- [ ] Correggere la causa riprodotta; separare modifica abbonamenti da tesseramento, impedire cancellazioni implicite e verificare guardia sul change tessera.
- [ ] Valutare RPC transazionale per socio e abbonamenti, mantenendo controllo concorrenza, permessi e vincoli sulle gite usate.
- [ ] Preservare prezzi storici e totale manuale; non sostituire indiscriminatamente il calcolo incrementale con il listino corrente.
- [ ] Aggiungere audit delle modifiche al tesseramento, senza esporre dati personali.

## Test di regressione
1. Tessera famiglia 50 EUR, due familiari coperti, totale nucleo 50.
2. Aggiungere Jolly al capofamiglia: totale 150.
3. Rimuovere Jolly inutilizzato: totale 50, family_discount invariato, tutti e tre ancora tesserati e visibili nell'elenco.
4. Riaprire e salvare senza modifiche: totale 50, versato 50, residuo 0.
5. Ripetere con totale manuale, listino variato, errore di rete, concorrenza e abbonamento con gite utilizzate (rimozione vietata).

Stato: diagnosi contabile confermata; causa della perdita del tesseramento non ancora riprodotta. Nessuna patch funzionale in questo commit.
