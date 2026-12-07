#!/usr/bin/env bash
# Prepara foto e video della gita del 1° dicembre 2026 a Cervinia per il Reel verticale 1080×1920.
# Gli originali (WhatsApp e Pixel) sono in originali/; il risultato va in assets/media/. Entrambe le cartelle restano
# fuori da git perché ritraggono i soci.
# - Video: ruotati come li mostra il telefono, ingranditi a coprire 1080×1920 (lanczos), 30 fps, senza audio.
# - Foto (1200×1600, 3:4): portate a 1080×1440 senza tagliare nessuno ai lati. Sopra, 360 px di cielo prolungando la
#   prima riga della foto (il cielo è uniforme); sotto, 120 px specchiati, coperti dai pulsanti di Instagram (lo
#   specchio della neve, più alto, disegnava delle V sulle tracce).
# - Paesaggi (stesse foto 3:4, senza persone): portati a 1920 px di altezza e tagliati ai lati a 1080 px, dal punto
#   indicato.
# - La ripresa dalla funivia fatta col Pixel (PXL_…, 4K verticale, HDR HLG in BT.2020 a 10 bit): convertita in SDR
#   BT.709 con il tonemapping mobius, che tiene il cielo blu e la neve bianca come nei video WhatsApp (hable scuriva
#   troppo il cielo), e ridotta a 1080×1920.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
SRC="originali"
OUT="assets/media"
mkdir -p "$OUT"
video() { # originale, nome
  ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Video 2026-12-02 at $1.mp4" -an \
    -vf "scale=1080:1920:force_original_aspect_ratio=increase:flags=lanczos,crop=1080:1920,fps=30,format=yuv420p" \
    -c:v libx264 -preset slow -crf 18 -movflags +faststart "$OUT/$2.mp4"
}
foto() { # originale, nome
  ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image 2026-12-02 at $1.jpeg" \
    -vf "scale=1080:1440:flags=lanczos,pad=1080:1920:0:360,fillborders=top=360:mode=smear,fillborders=bottom=120:mode=mirror" \
    -q:v 2 "$OUT/$2.jpg"
}
paesaggio() { # originale, nome, inizio del taglio in px (0–360)
  ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image 2026-12-02 at $1.jpeg" \
    -vf "scale=1440:1920:flags=lanczos,crop=1080:1920:$3:0" -q:v 2 "$OUT/$2.jpg"
}
video "09.14.25" panorama
video "09.14.26 (1)" comprensorio
video "09.14.26 (2)" seggiovia-ombra
video "09.14.26" gruppo-pista
foto "09.03.08 (2)" gruppo-1
foto "09.03.08" gruppo-2
foto "09.03.09" gruppo-3
foto "09.03.09 (2)" gruppo-4
paesaggio "09.03.09 (1)" sole 180
ffmpeg -nostdin -v error -y -i "$SRC/PXL_20261201_114237080.mp4" -an \
  -vf "zscale=t=linear:npl=203,format=gbrpf32le,zscale=p=bt709,tonemap=mobius:desat=0,zscale=t=bt709:m=bt709:r=tv,scale=1080:1920:flags=lanczos,fps=30,format=yuv420p" \
  -c:v libx264 -preset slow -crf 18 -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart "$OUT/funivia-pxl.mp4"
ls -1 "$OUT" | wc -l
