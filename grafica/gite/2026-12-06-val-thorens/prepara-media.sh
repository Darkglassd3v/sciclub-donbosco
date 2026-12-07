#!/usr/bin/env bash
# Prepara foto e video della gita del 6 dicembre 2026 a Val Thorens per il Reel verticale 1080×1920.
# Gli originali (Pixel e WhatsApp) sono in originali/; il risultato va in assets/media/. Entrambe le cartelle restano
# fuori da git perché ritraggono i soci.
# - Ripresa del Pixel (PXL_…, 4K verticale, HDR HLG in BT.2020 a 10 bit): convertita in SDR BT.709 con il
#   tonemapping mobius, come a Cervinia, e ridotta a 1080×1920, 30 fps, senza audio. Contiene tutto: il panorama
#   dalla pista, il rifugio sulla cresta e la discesa dietro al gruppo. La copia «~2» è solo i suoi primi 10 s.
# - Foto di gruppo (1200×1600, 3:4): portate a 1080×1440 senza tagliare nessuno ai lati. Sopra, 360 px di cielo prolungando la
#   prima riga della foto; sotto, 120 px specchiati, coperti dai pulsanti di Instagram.
# - Selfie (1600×1200, orizzontale 4:3): portato a 1920 px di altezza, quindi 2560 di larghezza, senza deformarlo;
#   nel video la camera lo scorre da sinistra a destra.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
SRC="originali"
OUT="assets/media"
mkdir -p "$OUT"
ffmpeg -nostdin -v error -y -i "$SRC/PXL_20261206_134800353.mp4" -an \
  -vf "zscale=t=linear:npl=203,format=gbrpf32le,zscale=p=bt709,tonemap=mobius:desat=0,zscale=t=bt709:m=bt709:r=tv,scale=1080:1920:flags=lanczos,fps=30,format=yuv420p" \
  -c:v libx264 -preset slow -crf 18 -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart "$OUT/pista.mp4"
foto() { # originale, nome
  ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image 2026-12-06 at $1.jpeg" \
    -vf "scale=1080:1440:flags=lanczos,pad=1080:1920:0:360,fillborders=top=360:mode=smear,fillborders=bottom=120:mode=mirror" \
    -q:v 2 "$OUT/$2.jpg"
}
foto "16.43.35" gruppo-1
foto "16.43.50" gruppo-3
foto "16.43.56" gruppo-6
ffmpeg -nostdin -v error -y -i "$SRC/WhatsApp Image 2026-12-06 at 16.43.59.jpeg" -vf "scale=-2:1920:flags=lanczos" -q:v 2 "$OUT/selfie.jpg"
ls -1 "$OUT" | wc -l
