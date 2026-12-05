# SPEC: Reel della gita del 1° dicembre 2026 a Cervinia (storia A, «La giornata»)

```text
GOAL:    chi guarda rivive la giornata in salita con il gruppo e, alla fine, vuole seguire il club
         per la prossima gita.
OUTPUT:  HyperFrames, 1080 x 1920, 30 fps, muto (la musica si sceglie in Instagram).
TIME:    24 s x 30 fps = 720 fotogrammi; ogni passaggio comincia su un mezzo secondo (griglia di
         120 bpm, 15 fotogrammi per battito), così un brano allegro tra 110 e 125 bpm scelto in
         Instagram ci cade sopra.
LOOK:    il fondo sono le riprese della gita, a colori naturali: nessuna velatura, grana o vignettatura
         sulle riprese (solo il finale «Seguici» tiene il suo velo blu rgba(8,76,141,0.88)).
         Inchiostro: bianco #FFFFFF per il titolo. Accento: giallo #FCCF02 solo sul tassello della data
         (testo blu #084C8D) e su «GRAZIE A TUTTI!».
         Titolo: Barlow Condensed 800, 250 px, maiuscolo, crenatura -1%, ombra 0 8px 28px rgba(0,0,0,0.35).
         Tassello della data: Barlow 700, 64 px, riquadro giallo con angoli di 10 px, inclinato di -4°
         come il cartellino della quota nelle grafiche del club; ombra 0 10px 24px rgba(0,0,0,0.25).
         Ringraziamento: Barlow Condensed 800, 190 px, giallo, stessa ombra del titolo.
OBJECTS: il Cervino (la cima sempre visibile nelle prime inquadrature), la funivia con i suoi cavi,
         la seggiovia e la sua ombra sulla neve, il sole sulle creste, lo sciatore che saluta,
         il gruppo del club con le racchette alzate, il logo tondo ufficiale (solo nel finale).
MOTION:  entrata dei testi: power4.out in 14 fotogrammi (scala 1.4 -> 1, sfocatura 12 -> 0 px,
         opacità 0 -> 1); tassello della data: back.out(2) in 12 fotogrammi, da -14° a -4°.
         Camera sulle foto: dopo lo scatto, spinta lenta lineare (scala 1.00 -> 1.06 fino alla fine
         della scena).
         Camera sul panorama iniziale: da 1.12 a 1.00 in 87 fotogrammi, power2.out.
PASSAGGI (richiesti dall'utente il 3/12, al posto dei tagli netti):
         - Dissolvenza fra riprese e paesaggi: il nuovo entra sopra il precedente in 0,4 s
           (power1.inOut); il precedente dura 0,4 s in più.
         - Scatto all'ingresso delle foto di gruppo: lampo bianco da 0.9 a 0 in 0,35 s (power2.out) e
           camera che si assesta da 1.10 a 1.00 nello stesso tempo (power3.out).
         - Fra una foto di gruppo e la successiva della stessa scena: dissolvenza di 0,2 s.
         - Verso il finale «Seguici»: dissolvenza di 0,5 s sopra la foto di gruppo.
ORDINE (deciso dall'utente il 3/12): due paesaggi, lo sciatore che saluta, due paesaggi, la prima
         foto di tutti insieme, un paesaggio, le ultime foto di gruppo col ringraziamento, il finale.
         Niente foto dello sciatore in azzurro da solo; il Cervino in foto è tolto perché ripete
         l'apertura.
SHOTS:
  0,0-2,9   apertura: panorama.mp4 da 0 s. La camera si allarga e scopre il Cervino. Si legge
            «CERVINIA» dal fotogramma 0 (è la copertina) e «1 DICEMBRE 2026» dal 0,2 s.
  2,5-4,9   funivia-pxl.mp4 da 0 s, in dissolvenza: dalla cabina della funivia, il sole, i cavi e le
            Alpi innevate. Niente testo. (Dal 6/12 la ripresa del Pixel, al posto del panorama da 6 s.)
  4,5-7,4   gruppo-pista.mp4 da 4,5 s, in dissolvenza: il gruppo in pista sotto il Cervino, lo
            sciatore che alza le braccia e saluta.
  7,0-8,9   sole.jpg (paesaggio tagliato in 9:16), in dissolvenza; la camera si allarga piano
            (1.08 -> 1.00).
  8,5-11,0  seggiovia-ombra.mp4 da 3,2 s, in dissolvenza: le ombre delle seggiole sulla neve, poi
            una seggiola passa vicina.
  11,0-12,9 gruppo-1: la prima foto di tutti insieme, entra con lo scatto; spinta lenta.
  12,5-14,5 funivia-pxl.mp4 da 9 s, in dissolvenza: le Alpi dall'alto, con i cavi che scendono.
            (Dal 6/12 la fine della ripresa del Pixel, al posto della seggiovia sulle piste.)
  14,5-19,4 gruppo-2, gruppo-3 ogni 0,5 s in dissolvenza, poi gruppo-4 fermo; entra con lo scatto.
            «GRAZIE A TUTTI!» entra a 15,5 s nel cielo sopra il gruppo e resta da solo 3,5 s, fino
            alla dissolvenza verso il finale.
  19,0-24,0 finale «Seguici» (compositions/seguici.html, dal video della stagione) con il
            comprensorio (comprensorio.mp4) sotto il velo blu, in dissolvenza: il logo entra a 19,3 s,
            poi mano, «Seguici», Instagram, Facebook e canale WhatsApp; tutto fermo da 21,8 s alla fine.
BANNED:  il fondo scuro con piccoli elementi nel mezzo; bagliori, particelle, gradienti viola;
         tutto che entra sfumando dal basso; testi che si muovono mentre si leggono; il logo fisso
         in un angolo; cornici, etichette d'angolo; filtri CSS sulle riprese; testi sotto i 1330 px
         o sopra i 168 px (fasce coperte da Instagram); lo specchio della neve visibile sopra i
         1800 px.
QA:      0,7 s (copertina: titolo e data leggibili e staccati, la cima del Cervino non coperta);
         2,7 s (dissolvenza verso la funivia del Pixel); 6,0 s (lo sciatore saluta); 7,2 s e 8,7 s
         (dissolvenze del sole); 11,03 s (lampo della prima foto di gruppo); 12,7 s (dissolvenza
         verso le Alpi del Pixel); 14,53 s (lampo); 16,5 s (ringraziamento leggibile, nessuno coperto);
         19,25 s (dissolvenza verso il finale); 23,8 s (finale completo, nessun testo fuori dalla
         fascia leggibile).
```
