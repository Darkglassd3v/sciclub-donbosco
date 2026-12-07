#!/usr/bin/env bash
# Prepara foto e video della gita del 6 dicembre 2026 a Val Thorens per il Reel verticale 1080×1920.
# Gli originali (Pixel e WhatsApp) sono in originali/; il risultato va in assets/media/. Entrambe le cartelle restano
# fuori da git perché ritraggono i soci. Prima di trattare una foto si guardano le sue dimensioni: arrivano verticali
# 3:4, orizzontali 4:3 e verticali 9:16.
# - Ripresa del Pixel (PXL_…, 4K verticale, HDR HLG in BT.2020 a 10 bit): convertita in SDR BT.709 con il
#   tonemapping mobius, come a Cervinia, e ridotta a 1080×1920, 30 fps, senza audio. Nel video ne resta solo la
#   discesa dietro al gruppo.
# - Paesaggi verticali 3:4 (1536×2048, senza persone in primo piano): portati a 1920 px di altezza e tagliati ai lati
#   a 1080 px, dal punto indicato. Il paesaggio verticale 9:16 (1152×2048) è solo ridotto.
# - Paesaggi orizzontali 4:3 (2048×1536) e selfie (1600×1200): portati a 1920 px di altezza senza deformarli; nel
#   video la camera li scorre di lato.
# - Foto di gruppo (1200×1600, 3:4): portata a 1080×1440 senza tagliare nessuno ai lati. Sopra, 360 px di cielo
#   prolungando la prima riga della foto; sotto, 120 px specchiati, coperti dai pulsanti di Instagram.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
SRC="originali"
OUT="assets/media"
mkdir -p "$OUT"
ffmpeg -nostdin -v error -y -i "$SRC/PXL_20261206_134800353.mp4" -an \
  -vf "zscale=t=linear:npl=203,format=gbrpf32le,zscale=p=bt709,tonemap=mobius:desat=0,zscale=t=bt709:m=bt709:r=tv,scale=1080:1920:flags=lanczos,fps=30,format=yuv420p" \
  -c:v libx264 -preset slow -crf 18 -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart "$OUT/pista.mp4"
verticale() { # originale, nome, inizio del taglio in px (0–360)
  ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image $1.jpeg" -vf "scale=1440:1920:flags=lanczos,crop=1080:1920:$3:0" -q:v 2 "$OUT/$2.jpg"
}
alta() { # originale, nome: alta 1920 px, larga quanto serve per non deformarla
  ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image $1.jpeg" -vf "scale=-2:1920:flags=lanczos" -q:v 2 "$OUT/$2.jpg"
}
verticale "2026-12-07 at 16.25.15 (2)" valle 180
verticale "2026-12-07 at 16.25.15" vetta 300
ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image 2026-12-07 at 16.25.16.jpeg" -vf "scale=1080:1920:flags=lanczos" -q:v 2 "$OUT/seggiovia.jpg"
alta "2026-12-07 at 16.25.16 (2)" panorama
alta "2026-12-07 at 16.25.16 (1)" creste
alta "2026-12-06 at 16.43.59" selfie
ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image 2026-12-06 at 16.43.56.jpeg" \
  -vf "scale=1080:1440:flags=lanczos,pad=1080:1920:0:360,fillborders=top=360:mode=smear,fillborders=bottom=120:mode=mirror" \
  -q:v 2 "$OUT/gruppo.jpg"
for f in "$OUT"/*.jpg; do echo "$(ffprobe -v error -show_entries stream=width,height -of csv=p=0 "$f") $f"; done
