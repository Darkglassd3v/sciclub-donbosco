# Reel della gita del 6 dicembre 2026 a Val Thorens

Reel per Instagram e Facebook, 1080 × 1920, 24,5 s, 30 fotogrammi al secondo, muto: la musica si sceglie in Instagram
al momento della pubblicazione. È costruito con HyperFrames, con le stesse scene e le stesse regole di stile del Reel di
Cervinia (`../2026-12-01-cervinia`). Ordine, tempi e passaggi sono in `SPEC.md`; i controlli fatti e i punti deboli in
`REVIEW.md`.

È fatto soprattutto di foto, come chiesto dall'utente il 7/12: della ripresa del Pixel resta solo la discesa dietro al
gruppo, e alla fine c'è una sola foto di tutti insieme, che resta a lungo. Altro materiale si mette in `originali/`.

## Materiale

Foto e video della gita mostrano i soci, quindi restano fuori da git: gli originali sono in `originali/` di questa
cartella, le copie pronte per il video in `assets/media/`; entrambe sono ignorate da git. Per rifare le copie:

```bash
cd grafica/gite/2026-12-06-val-thorens
bash prepara-media.sh
```

Lo script converte la ripresa del Pixel da HDR a SDR (stessi colori del Reel di Cervinia) e tratta ogni foto secondo
le sue proporzioni, senza deformarla: i paesaggi verticali tagliati ai lati, quelli orizzontali e il selfie alti 1920
px perché la camera li scorra, la foto di gruppo a tutta larghezza con il cielo prolungato in alto.

## Comandi

Dalla cartella `grafica/gite/2026-12-06-val-thorens`:

| Cosa | Comando |
| --- | --- |
| Anteprima modificabile nel browser | `npm run dev` |
| Controllo di regole e impaginazione | `npm run check` |
| Video in `renders/val-thorens-6-12.mp4` | `npm run render` |

Con la lingua del sistema in italiano conviene anteporre `LC_ALL=C` ai comandi che usano `ffmpeg`.

## Testi che si possono cambiare

- Titolo e data dell'apertura: variabili `titolo` e `data` di `compositions/apertura.html`.
- Ringraziamento: variabili `grazie-1` e `grazie-2` di `compositions/gruppo.html`.
- Il finale «Seguici» è lo stesso del video della stagione (`grafica/video-stagione`), con le creste fotografate durante
  la gita sotto il velo blu.
