# Gite

Una cartella per gita, con il nome `AAAA-MM-GG-luogo` così si ordinano per data. Ogni cartella tiene insieme:

- `originali/`: foto e video della gita così come arrivano (WhatsApp, Pixel). **Fuori da git**: ritraggono i soci e il
  repository è pubblico (vedi `.gitignore`);
- il progetto HyperFrames del Reel (`index.html`, `compositions/`, `prepara-media.sh`, `SPEC.md`, `README.md`);
- `assets/media/`: le copie degli originali pronte per il video, rifatte da `prepara-media.sh` (fuori da git);
- `renders/`: i video finiti (fuori da git).

| Cartella | Cosa |
|---|---|
| [`2026-12-01-cervinia/`](2026-12-01-cervinia/) | Reel della gita del 1° dicembre 2026 a Cervinia, 24 s, pubblicabile |
| [`2026-12-06-val-thorens/`](2026-12-06-val-thorens/) | Reel della gita del 6 dicembre 2026 a Val Thorens, 24,5 s, soprattutto foto |
| [Cervinia, 15 dicembre 2026](2026-15-12-cervinia/reel-natale/) | Video finale di auguri e note di montaggio, 24 s |
| [Reel dello Sci Club](reel-sciclub/) | Video finale di presentazione e note di montaggio, 29,3 s |

Per gli ultimi due Reel, il video finale è incluso nel repository. I progetti HyperFrames e i materiali originali sono nell’archivio locale ignorato `grafica/gite/originali/`.

Per una gita nuova: si crea la cartella, si mettono foto e video in `originali/` e si parte da una copia del progetto
più simile (senza `originali/`, `assets/media/`, `renders/`, `.hyperframes/` e `.thumbnails/`).
