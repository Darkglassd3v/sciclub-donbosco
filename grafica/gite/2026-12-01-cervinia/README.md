# Reel della gita del 1° dicembre 2026 a Cervinia

Reel per Instagram e Facebook, 1080 × 1920, 24 s, 30 fotogrammi al secondo, muto: la musica si sceglie in
Instagram al momento della pubblicazione. È costruito con HyperFrames (pagine HTML trasformate in video).

La storia è la A, «La giornata», di `STORYLINES.md`, con l'ordine delle inquadrature deciso poi dall'utente.
Ordine, tempi, passaggi e regole di stile sono in `SPEC.md`; i controlli fatti e i punti deboli in `REVIEW.md`.

## Materiale

Foto e video della gita mostrano i soci, quindi restano fuori da git: gli originali sono nella cartella
`originali/` di questa cartella, le copie pronte per il video in `assets/media/`; entrambe sono ignorate da git. Per
rifare le copie:

```bash
cd grafica/gite/2026-12-01-cervinia
bash prepara-media.sh
```

Lo script porta le riprese a 1080 × 1920 a 30 fotogrammi al secondo, senza audio, e le foto 3:4 a tutta larghezza
con il cielo prolungato in alto. La ripresa dalla funivia fatta col Pixel (`PXL_20261201_114237080.mp4`, 4K HDR)
viene convertita in SDR, così i colori sono gli stessi dei video WhatsApp.

## Comandi

Dalla cartella `grafica/gite/2026-12-01-cervinia`:

| Cosa | Comando |
| --- | --- |
| Anteprima modificabile nel browser | `npm run dev` |
| Controllo di regole e impaginazione | `npm run check` |
| Video finale in `renders/cervinia-1-12.mp4` | `npm run render` |

Con la lingua del sistema in italiano conviene anteporre `LC_ALL=C` ai comandi che usano `ffmpeg`, perché i decimali
con la virgola ne confondono i parametri.

## Testi che si possono cambiare

- Titolo e data dell'apertura: variabili `titolo` e `data` di `compositions/apertura.html`.
- Ringraziamento: variabili `grazie-1` e `grazie-2` di `compositions/gruppo.html`.
- Il finale «Seguici» è lo stesso del video della stagione (`grafica/video-stagione`), con il comprensorio di
  Cervinia sotto il velo blu.

## Pubblicazione

- Musica: scelta in Instagram, possibilmente un brano allegro tra 110 e 125 bpm, così i passaggi cadono sul ritmo.
- Copertina: il primo fotogramma, con «Cervinia» già sullo schermo.
- Didascalia proposta:

  > Cervinia, 1° dicembre 2026: funivia, seggiovia, piste sotto il Cervino e un gruppo fantastico.
  > Grazie a tutti per la giornata! Seguici per non perdere la prossima gita.
  > #sciclubdonbosco #asti #cervinia #breuilcervinia #sci #montagna
