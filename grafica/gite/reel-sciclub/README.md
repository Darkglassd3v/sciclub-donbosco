# Reel di presentazione dello Sci Club Don Bosco Asti

[Video finale in verticale](renders/sciclub-don-bosco-reel-logo.mp4) · 29,3 s · 1080 × 1920 · 30 fps · H.264

«Stanco di sciare da solo?» apre una sequenza di panorami, discese e foto di gruppo delle gite a Cervinia e Val Thorens. Le foto mostrano i pullman, i corsi per adulti e bambini e la festa davanti ai bus. Una sola schermata riunisce le fermate Asti, Felizzano, Opessina–Montegrosso e Portacomaro.

Il montaggio usa HyperFrames 0.10.43 e GSAP. In `index.html` le scritte entrano per brevi gruppi di parole e le foto orizzontali scorrono per mostrare più persone. Il logo laterale da 156 px si spegne al taglio sulla schermata blu. `compositions/seguici.html` riprende il tap del Reel di Cervinia e mostra per sette secondi la chiusura con sito e canali social. I fotogrammi chiave sono stati controllati in Chrome. Il file è senza audio per l’aggiunta della musica in Instagram.

Sul computer di montaggio, il progetto sorgente è in `grafica/gite/originali/reel-sciclub/`, con i media preparati in `assets/media/`. Per rigenerare il file, eseguire dalla cartella del progetto:

```bash
npx --yes hyperframes@0.10.43 render -f 30 -q looks --sdr -o renders/sciclub-don-bosco-reel-logo.mp4
```
