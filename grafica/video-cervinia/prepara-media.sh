#!/usr/bin/env bash
# Prepara foto e video della gita del 1° dicembre 2026 a Cervinia per il Reel verticale 1080×1920.
# Gli originali (WhatsApp) sono in ../../1-12-26-cervinia; il risultato va in assets/media/, fuori da git perché
# ritrae i soci.
# - Video: ruotati come li mostra il telefono, ingranditi a coprire 1080×1920 (lanczos), 30 fps, senza audio.
# - Foto (1200×1600, 3:4): portate a 1080×1440 senza tagliare nessuno ai lati. Sopra, 360 px di cielo prolungando la
#   prima riga della foto (il cielo è uniforme); sotto, 120 px specchiati, coperti dai pulsanti di Instagram (lo
#   specchio della neve, più alto, disegnava delle V sulle tracce).
# - Paesaggi (stesse foto 3:4, senza persone): portati a 1920 px di altezza e tagliati ai lati a 1080 px, dal punto
#   indicato.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
SRC="../../1-12-26-cervinia"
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
video "09.14.26 (3)" seggiovia
video "09.14.26" gruppo-pista
foto "09.03.08 (2)" gruppo-1
foto "09.03.08" gruppo-2
foto "09.03.09" gruppo-3
foto "09.03.09 (2)" gruppo-4
paesaggio "09.03.09 (1)" sole 180
ls -1 "$OUT" | wc -l
