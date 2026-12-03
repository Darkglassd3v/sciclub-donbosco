# Revisione del Reel di Cervinia (3/12/2026)

## Scelte

- **Storia scelta: A, «La giornata»** (`STORYLINES.md`). Non costruite: B, «Il Cervino non si muove», e C,
  «Tre impianti, un gruppo».
- **Inquadratura delle foto (3:4):** stanno nel 9:16 a tutta larghezza, senza tagliare nessuno ai lati.
  - In alto, 360 px di cielo, ottenuti prolungando la prima riga della foto.
  - In basso, 120 px specchiati, coperti dai pulsanti di Instagram.
  - Uno specchio più alto disegnava delle V sulle tracce della neve, quindi è stato scartato.
- **Scatti quasi uguali:** i 4 dello sciatore e i 4 del gruppo sono usati come passo animato, a 0,5 s l'uno, invece
  di sceglierne uno solo.
- **Funivia:** la ripresa che sembrava la funivia mostra il comprensorio con un rifugio. La funivia, con i cavi e
  la cabina, è nel panorama da 6 s, e la seconda ripresa usa quel tratto. Il comprensorio fa da sfondo al finale.
- **Finale «Seguici»:** è quello del video della stagione. Il logo entra a 0,3 s invece che a 0,45 s, quando la
  dissolvenza dalla foto di gruppo è a metà.
- **Passaggi (richiesta dell'utente del 3/12):** la prima versione aveva solo tagli netti. Ora le riprese video si
  uniscono con dissolvenze di 0,4 s; le due scene di foto entrano come uno scatto (lampo bianco e camera che si
  assesta); fra una foto e l'altra c'è una dissolvenza di 0,2 s; il finale entra in dissolvenza di 0,5 s.
- **«Grazie a tutti!» più lungo (richiesta dell'utente del 3/12):** resta da solo 3,5 s invece di 2 s; il video passa
  da 22 a 23,5 s.

## Cosa è stato misurato e cosa solo guardato

- **Misurato:** `check` passa con 0 errori. Testi nella fascia leggibile del Reel, tra 168 e 1330 px, controllati
  sui fotogrammi del finale (ultima riga a circa 1316 px).
- **Solo guardato:** i fogli di `snapshot --review` della prima versione e, dopo i passaggi nuovi, i fotogrammi del
  video finale a metà di ogni dissolvenza e di ogni lampo (2,7, 4,7, 7,2, 9,03, 9,6, 11,2, 13,53, 14,1, 16,5, 18,75 e
  23,3 s).
- **Audio:** il video è muto. La musica si sceglie in Instagram e nessuno l'ha ancora sentita sul video.

## Punto più debole

- **Gruppo in pista (11–13,5 s):** le persone sono in fondo all'inquadratura originale, con le teste intorno ai
  1430 px, dentro la fascia della didascalia di Instagram. Spostarle più in alto lascerebbe un vuoto in basso.
  Con più tempo: un'altra ripresa del gruppo, fatta più da lontano.
- **Riprese di WhatsApp:** sono a 576 px di larghezza; ingrandite a 1080 restano morbide rispetto alle foto.
- **Dissolvenze fra le pose:** per 0,2 s due pose dello stesso soggetto si sovrappongono e si vede una doppia figura.
  È l'effetto della dissolvenza chiesta; se disturba, basta togliere quelle tre righe dalle scene sciatore e gruppo.

## Avvisi tenuti di proposito

- `film_silent`: i Reel del club si pubblicano muti e la musica si sceglie in Instagram.
- `timeline_track_too_dense` (sciatore, gruppo): le 4 foto di ciascuna scena sono un unico passo animato e si
  modificano insieme.
- `content_overlap` a 0,25 s: per un istante il tassello della data, mentre entra ingrandito, tocca il titolo.
