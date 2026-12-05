# Mailing list con VOXmail

Lo Sci Club invia le sue comunicazioni via email con VOXmail (voxmail.it). Questa guida spiega come VOXmail
organizza i destinatari, come deve essere fatto il file da importare e come scaricarlo dal gestionale.
Le informazioni su VOXmail vengono dal suo manuale ufficiale (fonti in fondo), consultato il 4/12/2026.

## Come VOXmail organizza i destinatari

- **Contatti** (nel menu «Utenti»): ogni contatto è un indirizzo email, con i suoi dati.
- **Dati contatti**: i campi di ogni contatto oltre all'email, per esempio Nome e Cognome. Si creano una volta sola in
  «Impostazioni» › «Dati contatti»; ognuno ha un «nome interno», che serve per le integrazioni e i moduli.
- **Gruppi**: sono le liste a cui si spedisce una newsletter. Un contatto può stare in più gruppi. Un gruppo può
  essere «attivo automaticamente per i nuovi contatti», cioè ricevere chiunque si iscriva.
- **Stato del contatto**: VOXmail esclude da ogni invio, anche se sono nel gruppo:
  - i **disiscritti**, che hanno chiesto di non ricevere più nulla. L'amministratore non può riattivarli in nessun
    modo: solo il contatto stesso può farlo. Tentare di aggirare il blocco (per esempio reimportandoli o scrivendo
    loro con altri strumenti) può far chiudere l'account;
  - i **disabilitati a mano** dall'amministratore, riattivabili in ogni momento;
  - i **disabilitati automaticamente** per errori di consegna. Basta un solo errore «casella inesistente», oppure
    più errori consecutivi.
- **Campi iscrizione** («Impostazioni» › «Campi iscrizione»): decidono quali dati e quali gruppi chi si iscrive da
  solo, con il modulo pubblico, può compilare o scegliere.

## Il file da importare

VOXmail importa file **Excel (xls, xlsx)**, **OpenOffice**, **CSV** (separati da virgola), **sCSV** (separati da
punto e virgola, come li salva l'Excel italiano), **TSV** e **VCF**. Si può anche incollare un pezzo di foglio di
calcolo in una casella di testo.

Regole per un file che si importa senza sorprese:

1. **La prima riga contiene i nomi delle colonne**, le righe successive un contatto ciascuna. Nessuna riga di titolo
   sopra le intestazioni.
2. **Un indirizzo email per riga, una sola volta.** Se due soci della stessa famiglia hanno lo stesso indirizzo, il
   file ne contiene una riga sola.
3. **Codifica UTF-8** per i CSV: VOXmail non accetta UTF-16.
4. **Solo indirizzi validi**: le righe senza email o con un indirizzo sbagliato finiscono nel rapporto degli errori.

Colonne consigliate per i soci:

| Colonna | Campo VOXmail | A cosa serve |
| --- | --- | --- |
| Email | indirizzo email | obbligatoria |
| Nome, Cognome | dati contatti | per scrivere «Ciao Mario» nelle newsletter |
| Sesso | dato contatto | M o F, per scrivere «Caro» o «Cara» |
| Stagione | dato contatto | per sapere in quale stagione il socio era iscritto |
| Abbonamento | dato contatto | per scrivere solo a chi ha l'abbonamento del martedì, del sabato o della domenica |
| Corso, Presciistica | dati contatti | per scrivere solo agli iscritti a un corso o alla presciistica |
| Sci club | dato contatto | per distinguere i soci degli sci club affiliati |

## Importare il file in VOXmail

La prima volta, una sola volta:

1. In «Impostazioni» › «Dati contatti» creare i campi Nome, Cognome, Sesso, Stagione, Abbonamento, Corso,
   Presciistica e Sci club, tutti di tipo testo.
2. Creare il gruppo della stagione, per esempio «Soci 2026/27».

A ogni aggiornamento della lista:

1. Nel menu «Utenti» aprire l'importazione dei contatti e caricare il file.
2. Associare ogni colonna del file al campo VOXmail con lo stesso nome.
3. Scegliere il gruppo della stagione e, per i duplicati, l'opzione che **aggiorna i contatti già presenti**.
4. Avviare l'importazione e guardare il rapporto: righe lette, contatti inseriti o aggiornati, errori. Le righe in
   errore si scaricano in un file CSV, si correggono e si ricaricano.

I disiscritti restano disiscritti anche se il loro indirizzo è nel file: l'importazione non li riattiva.

### Liste per attività (segmenti)

Per scrivere solo a una parte dei soci, per esempio a chi ha l'abbonamento della domenica:

1. Nel menu «Utenti» cercare i contatti con il campo Abbonamento che contiene «Domenica».
2. Selezionarli tutti con la casella accanto al titolo della colonna «Email» e poi «seleziona tutti».
3. Dal menu delle operazioni scegliere «Aggiungi a» e il gruppo, per esempio «Gite della domenica», poi «aggiorna
   selezionati».

## Preparare il file dal gestionale

Dalla versione 3.27.0 il file si scarica dalla pagina **Elenco soci** con il pulsante viola con la busta, **File per
VOXmail (mailing list)**, accanto ai due pulsanti Excel. Lo vede solo chi ha il permesso del Riepilogo, perché il
file contiene gli indirizzi email.

Il file `voxmail-soci-2026-27-AAAA-MM-GG.xlsx` (foglio «VOXmail») è già pronto per l'importazione:

- contiene sempre **tutti i soci della stagione**, anche se in pagina c'è una ricerca o il filtro per sci club;
- la prima riga ha le intestazioni Email, Nome, Cognome, Sesso, Stagione, Abbonamento, Corso, Presciistica e Sci
  club, senza righe di titolo sopra;
- ogni indirizzo compare una volta sola, scritto in minuscolo. Una famiglia che condivide l'indirizzo ha una riga
  sola, con il nome e il sesso del capofamiglia e gli abbonamenti, i corsi e la presciistica di tutti, uniti con
  « + »: chi scrive agli iscritti di un corso raggiunge anche il genitore del bambino;
- il Sesso (dalla versione 3.28.0) è M o F, quello scelto nella scheda del socio; vuoto se non è scelto;
- i soci senza email non ci sono. Quelli con un indirizzo scritto male non ci sono e vengono nominati nell'avviso
  giallo in alto, così si corregge l'indirizzo nella loro scheda e si riscarica il file.

Al 4/12/2026 i soci iscritti alla stagione con un'email sono 142, con 134 indirizzi diversi, perché alcune famiglie
condividono lo stesso indirizzo; tutti gli indirizzi sono validi. I soci delle stagioni passate (circa 5.500, dal
vecchio foglio Google) non hanno email registrate.

## Privacy

- Il modulo di tesseramento 2026/2027 informa che all'indirizzo email del socio arrivano le comunicazioni sul
  tesseramento e sulle attività del club (punto 3 dell'informativa). Contiene anche il «Consenso per comunicazioni
  commerciali» in ambito sportivo. Entrambi sono firmati con l'unica firma in fondo alla pagina.
- VOXmail agisce come responsabile del trattamento; lo Sci Club resta titolare. Le condizioni di VOXmail vietano di
  caricare contatti per cui non c'è un consenso dimostrabile.
- Nella lista vanno quindi solo i soci che hanno firmato il modulo. Chi chiede di non ricevere più email si
  disiscrive da VOXmail (link in fondo a ogni newsletter) e non va più reinserito.
- Dall'ottobre 2026, dopo un provvedimento del Garante, VOXmail chiede di gestire il tracciamento personale di
  aperture e clic: i moduli d'iscrizione mostrano la casella «Consenti tracciamento personale». Va scelta la
  modalità adatta in «Impostazioni».
- Il file scaricato contiene dati personali: va cancellato dal computer dopo l'importazione.

## Fonti

- [Manuale VOXmail: Gestione iscritti](https://www.voxmail.it/manuale/gestione-iscritti)
- [VOXmail: L'importazione contatti si rinnova](https://www.voxmail.it/blog/2016/04/26/limportazione-contatti-si-rinnova)
- [Manuale VOXmail: Integrazione avanzate / API](https://www.voxmail.it/manuale/avanzate)
- [Manuale VOXmail: Privacy - GDPR](https://www.voxmail.it/manuale/privacy-gdpr)
