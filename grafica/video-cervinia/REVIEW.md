# Revisione del Reel di Cervinia (3/12/2026)

## Scelte

- **Storia scelta: A, «La giornata»** (`STORYLINES.md`). Non costruite: B, «Il Cervino non si muove», e C,
  «Tre impianti, un gruppo».
- **Ordine delle inquadrature (deciso dall'utente il 3/12):**
  - due paesaggi: il panorama col titolo e la funivia;
  - lo sciatore che saluta in pista;
  - due paesaggi: il sole sulle creste e le ombre della seggiovia;
  - la prima foto di tutti insieme, poi un paesaggio, le Alpi dalla funivia;
  - le ultime foto di gruppo col ringraziamento e il finale.
  - Tolte, su richiesta, le foto dello sciatore in azzurro da solo.
  - Tolta anche la foto del Cervino, perché ripeteva l'inquadratura dell'apertura.
- **Inquadratura delle foto di gruppo (3:4):** stanno nel 9:16 a tutta larghezza, senza tagliare nessuno ai lati.
  - In alto, 360 px di cielo, ottenuti prolungando la prima riga della foto.
  - In basso, 120 px specchiati, coperti dai pulsanti di Instagram.
  - Uno specchio più alto disegnava delle V sulle tracce della neve, quindi è stato scartato.
- **Paesaggio del sole:** senza persone, quindi è tagliato ai lati in 9:16 invece di allungare il cielo.
- **Funivia:** la ripresa che sembrava la funivia mostra il comprensorio con un rifugio, e fa da sfondo al finale.
- **Ripresa del Pixel (richiesta dell'utente del 6/12):** 12 s girati dalla cabina della funivia, in 4K verticale.
  - È usata due volte: l'inizio (il sole, i cavi e le Alpi) come seconda inquadratura, la fine (le Alpi ampie con
    i cavi che scendono) come paesaggio fra le foto di gruppo.
  - Sostituisce le due riprese di paesaggio meno belle: il panorama da 6 s, con i cavi, e la seggiovia sulle piste.
    Nessuna inquadratura con persone è stata tolta.
  - È HDR (HLG, BT.2020, 10 bit). Senza conversione sarebbe slavata accanto ai video WhatsApp: `prepara-media.sh`
    la porta in SDR BT.709 con il tonemapping mobius. Il tonemapping hable è stato scartato perché scuriva il cielo.
- **Passaggi (richiesta dell'utente del 3/12):** la prima versione aveva solo tagli netti.
  - Riprese e paesaggi si uniscono con dissolvenze di 0,4 s.
  - Le foto di gruppo entrano come uno scatto: lampo bianco e camera che si assesta.
  - Fra le ultime foto di gruppo c'è una dissolvenza di 0,2 s.
  - Il finale entra in dissolvenza di 0,5 s.
- **«Grazie a tutti!» più lungo (richiesta dell'utente del 3/12):** resta da solo 3,5 s invece di 2 s.
- **Finale «Seguici»:** è quello del video della stagione. Il logo entra a 0,3 s invece che a 0,45 s, quando la
  dissolvenza dalla foto di gruppo è a metà.
- **Data dell'apertura:** il tassello giallo è staccato di 56 px dal titolo. Più vicino, girato di -4°, sfiorava le
  lettere e il controllo del contrasto misurava il bianco del titolo sul giallo.

## Cosa è stato misurato e cosa solo guardato

- **Misurato:** `check` passa con 0 errori e senza avvisi di impaginazione o di contrasto. Testi nella fascia
  leggibile del Reel, tra 168 e 1330 px, controllati sui fotogrammi del finale (ultima riga a circa 1316 px). Il
  video finale dura 24,0 s, 720 fotogrammi, 1080 × 1920.
- **Solo guardato:** i fogli di `snapshot --review` della prima versione e, nella versione finale, i fotogrammi a metà
  di ogni dissolvenza e di ogni lampo (0,7, 2,7, 4,7, 6,0, 7,2, 8,7, 11,03, 12,7, 14,53, 16,5, 19,25 e 23,8 s). Con la ripresa del Pixel (6/12):
  0,7, 2,7, 3,5, 4,3, 4,7, 12,3, 12,7, 13,5, 14,3 e 14,6 s.
- **Audio:** il video è muto. La musica si sceglie in Instagram e nessuno l'ha ancora sentita sul video.

## Punto più debole

- **Gruppo in pista (4,5–7 s):** le persone sono in fondo all'inquadratura originale, con le teste intorno ai
  1430 px, dentro la fascia della didascalia di Instagram. Spostarle più in alto lascerebbe un vuoto in basso.
  Con più tempo: un'altra ripresa del gruppo, fatta più da lontano.
- **Riprese di WhatsApp:** sono a 576 px di larghezza; ingrandite a 1080 restano morbide rispetto alle foto e,
  dal 6/12, rispetto alla ripresa del Pixel, che è nitida.
- **Dissolvenze fra le pose:** per 0,2 s due pose del gruppo si sovrappongono e si vede una doppia figura. È
  l'effetto della dissolvenza chiesta; se disturba, basta togliere quelle due righe dalla scena gruppo.

## Avvisi tenuti di proposito

- `film_silent`: i Reel del club si pubblicano muti e la musica si sceglie in Instagram.
