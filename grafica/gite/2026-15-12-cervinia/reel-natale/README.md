# Auguri da Cervinia

[Video finale in verticale](renders/cervinia-buon-natale-schermo-intero.mp4) · 24 s · 1080 × 1920 · 30 fps · H.264

Reel di auguri della gita del 15 dicembre 2026. Apre con il Cervino e la data, alterna riprese del Pixel e foto di gruppo ricevute via WhatsApp e chiude con «Seguici». La mano tocca il logo e compaiono Instagram, Facebook e il canale WhatsApp, con grafica bordeaux e avorio. Le foto di gruppo riempiono lo schermo e la foto orizzontale scorre lungo il gruppo. Il file è senza audio per l’aggiunta della musica in Instagram.

Il montaggio usa HyperFrames 0.10.43 e GSAP. `prepara-media.sh` adatta le foto e converte le riprese del Pixel da HDR a SDR. `index.html` imposta la sequenza, le composizioni in `compositions/` animano la località, gli auguri e il finale. I fotogrammi chiave sono stati controllati in Chrome.

Sul computer di montaggio, il progetto sorgente è in `grafica/gite/originali/2026-15-12-cervinia/reel-natale/`, con i media preparati in `assets/media/`. Per rigenerare il file, eseguire dalla cartella del progetto:

```bash
bash prepara-media.sh
npx --yes hyperframes@0.10.43 render -f 30 -q looks --sdr -o renders/cervinia-buon-natale-schermo-intero.mp4
```
