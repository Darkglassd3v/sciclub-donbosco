# Revisione della bozza del Reel di Val Thorens (7/12/2026)

## Scelte

- **Struttura:** quella del Reel di Cervinia, richiesta dall'utente il 7/12. Tre riprese, il selfie, la valle, le foto
  di gruppo col ringraziamento e il finale.
- **Una sola ripresa:** il Pixel ha girato 23 s, dalla valle alla discesa dietro al gruppo. Le quattro riprese del video
  sono quattro tratti diversi della stessa ripresa. La copia `PXL_…~2.mp4` contiene solo i primi 10 s e non è usata.
- **Foto di gruppo:** dei 6 scatti quasi uguali ne restano 3 (il primo, il terzo e l'ultimo), come le pose che cambiano
  a Cervinia.
- **Selfie:** è orizzontale (4:3). Prolungare il cielo, come nelle altre foto, disegnava righe verticali sulle case;
  la foto è quindi alta 1920 px e larga 2560, senza deformarla, e la camera la scorre dal sorriso al gruppo e alla
  scritta. Dei due selfie quasi uguali ne resta uno.
  - Nella prima bozza il selfie era stato trattato come verticale e risultava stirato in altezza: l'utente l'ha
    notato il 7/12 e la scena ora dura 2,9 s invece di 2,4 s, il video 21 s invece di 20,5.
- **Gruppo piccolo nella foto:** la spinta lenta arriva a 1.15 invece di 1.06.

## Cosa è stato misurato e cosa solo guardato

- **Misurato:** `check` passa con 0 errori, 0 problemi di impaginazione e tutti i testi con contrasto WCAG AA. Il
  video dura 21 s, 1080 × 1920. Le dimensioni di ogni originale sono state lette con `ffprobe` (3:4 verticali le foto
  di gruppo, 4:3 orizzontali i selfie).
- **Solo guardato:** i fotogrammi a 0,7, 2,7, 4,7, 7,03, 7,8, 8,6, 9,4, 9,7, 11,53, 13, 15,8 e 20,8 s, con il
  selfie confrontato con l'originale.
- **Audio:** il video è muto; la musica si sceglie in Instagram.

## Punti deboli (cosa servirebbe)

- **Poche riprese:** tutte le riprese vengono dalla stessa discesa e la valle si vede due volte (apertura e 9 s). Con
  altro materiale, ad esempio impianti, il gruppo in pista da vicino o il pranzo, si sostituiscono la cresta o la valle.
- **Un solo posto per le foto:** selfie e foto di gruppo sono tutti davanti alla scritta. Una foto di gruppo in pista
  darebbe più varietà.
- **Selfie:** in 9:16 si vede meno di metà della foto alla volta: tutti passano davanti alla camera, ma il gruppo
  intero non è mai in un solo fotogramma. Lo scorrimento è veloce (1480 px in 2,2 s).

## Avvisi tenuti di proposito

- `film_silent`: i Reel del club si pubblicano muti e la musica si sceglie in Instagram.
