#!/bin/bash
# Prove delle pagine vere in Chrome headless, senza dipendenze: copia web/ in
# una cartella temporanea, in ogni pagina provata mette fake-supabase.js al
# posto di supabase-js (le risposte arrivano quando e come dice la prova) e
# legge l'esito dal titolo: "RISULTATO scheda=ok ricerca=NO(...)".
#
#   bash test-browser/esegui.sh [cartella web]    (di default ../web)
#
# Ogni prova: pagina, script e, se serve, la larghezza della finestra in px
# (la stessa prova a 1280 e a 500, il minimo di Chrome headless, vede la tabella
# e le schede del telefono).
#
# Chrome: google-chrome o chromium, oppure la variabile CHROME.
set -u
QUI="$(cd "$(dirname "$0")" && pwd)"
WEB="${1:-$QUI/../web}"
CHROME="${CHROME:-$(command -v google-chrome || command -v google-chrome-stable || command -v chromium || command -v chromium-browser || true)}"
[ -n "$CHROME" ] || { echo "Chrome non trovato: installalo o imposta CHROME."; exit 1; }
PORTA="${PORTA:-8765}"

TMP="$(mktemp -d)"
cp -r "$WEB/." "$TMP/"
cp "$QUI"/*.js "$TMP/"
(cd "$TMP" && exec python3 -m http.server "$PORTA" --bind 127.0.0.1 >/dev/null 2>&1) &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null; rm -rf "$TMP"' EXIT
for _ in $(seq 50); do (echo > "/dev/tcp/127.0.0.1/$PORTA") 2>/dev/null && break; sleep .1; done

falliti=0
for prova in "index.html scheda-socio.js" "index.html letture-insieme.js" "elenco.html letture-insieme.js" "bilancio.html letture-insieme.js" "stampe.html letture-insieme.js" "index.html scheda-note.js" "index.html profilo-utente.js 1280" "index.html profilo-utente.js 500" "index.html scheda-sesso.js" "index.html prefisso-telefono.js" "index.html scheda-scarica.js" "index.html soci-cerca-tessera.js" "index.html doppioni.js" "index.html metodo-pagamento.js" "admin.html pagamenti-metodo.js" "admin.html pagamenti-parte.js 1280" "admin.html pagamenti-parte.js 500" "admin.html pagamenti-metodo.js 500" "index.html ricerca-anteprima.js" "index.html ricerca-anteprima.js 500" "index.html scheda-da-indirizzo.js" "index.html scheda-sola-lettura.js" "index.html scheda-sola-lettura.js 500" "elenco.html elenco-soci.js" "elenco.html elenco-note.js" "elenco.html elenco-voxmail.js" "elenco.html elenco-sesso.js" "elenco.html elenco-telefono.js" "elenco.html elenco-archivio.js 1280" "elenco.html elenco-archivio.js 500" "elenco.html elenco-soci.js 500" "index.html rete-assente.js" "index.html risposta-persa.js" "index.html presciistica.js" "index.html famiglia.js" "index.html registra-famiglia.js 1280" "index.html registra-famiglia.js 500" "index.html tessere-libere.js" "index.html tessera-doppia.js" "index.html errori.js" "index.html codice-fiscale.js" "index.html importi.js" "index.html arrivo.js" "index.html soci-campi.js" "index.html accesso-errore.js" "index.html scheda-a-meta.js" "index.html ricerca-soci.js" "index.html salva-ripetuto.js" "index.html conferma-tessera.js" "index.html conferma-tipo-tessera.js" "index.html conferma-cognome-nome.js" "index.html senza-assicurazione.js" "index.html conferma-pagamento.js" "index.html conferma-pagamento.js 500" "index.html pagante-illeggibile.js" "index.html pagante-iscritto.js" "index.html totale-fisso.js" "social.html importi-social.js" "social.html social-salva.js" "social.html social-ritrovo.js" "social.html post-rubrica.js" "social.html campagne.js" "social.html campagne-solo-social.js" "social.html spese-post.js" "social.html campagne-modifiche.js" "social.html social-rinvio.js" "social.html social-carosello.js" "social.html social-tipi.js 1400" "social.html social-adatta.js" "social.html caricamento.js" "social.html caricamento-errore.js" "admin.html caricamento-fallito.js" "admin.html cifre-leggibili.js" "admin.html cifre-leggibili.js 500" "riepilogo.html caricamento-fallito.js" "bilancio.html caricamento-fallito.js" "bilancio.html bilancio-movimenti.js" "bilancio.html bilancio-rimborsi.js" "bilancio.html bilancio-credito.js" "bilancio.html bilancio-credito.js 500" "bilancio.html bilancio-persona.js" "bilancio.html bilancio-persona.js 500" "bilancio.html bilancio-post.js" "bilancio.html bilancio-post.js 500" "bilancio.html bilancio-modifica.js" "bilancio.html bilancio-modifica.js 500" "bilancio.html bilancio-pubblicita.js" "bilancio.html bilancio-pubblicita.js 500" "bilancio.html bilancio-movimenti.js 500" "stagione.html caricamento-fallito.js" "utenti.html caricamento-fallito.js" "impostazioni.html caricamento-fallito.js" "gestione.html caricamento-fallito.js" "assicurazione.html caricamento-fallito.js" "social.html caricamento-fallito.js" "assicurazione.html assicurazione.js" "assicurazione.html assicurazione-riepilogo.js" "assicurazione.html assicurazione-riepilogo.js 500" "assicurazione.html assicurazione-scarico.js" "assicurazione.html assicurazione-conferma.js" "assicurazione.html ricerca-vecchia.js" "assicurazione.html assicurazione-carattere.js" "assicurazione.html assicurazione-selezione.js" "assicurazione.html assicurazione-selezione.js 500" "assicurazione.html assicurazione-acconto.js" "assicurazione.html assicurazione-acconto.js 500" "assicurazione.html assicurazione-liste.js" "assicurazione.html assicurazione-liste.js 500" "assicurazione.html assicurazione-casella.js" "assicurazione.html assicurazione-casella.js 500" "assicurazione.html assicurazione-salvata.js" "elenco.html elenco-excel.js" "riepilogo.html riepilogo-tesserati.js" \
             "admin.html realtime.js" "admin.html pagamenti-cerca.js" "admin.html pagamenti-cerca-tessera.js" "admin.html pagamenti-ordine.js" "admin.html pagamenti-ordine.js 500" "admin.html pagamenti-tessera.js" "admin.html pagamenti-tessera.js 500" "admin.html pagamenti-solleciti.js" "admin.html pagamenti-solleciti.js 500" "admin.html pagamenti-excel.js" "admin.html pagamenti-excel.js 500" "utenti.html utenti-superadmin.js" "stagione.html stagione.js" "password.html password.js" "login.html accesso-accessibile.js" "login.html accesso-google.js" "impostazioni.html impostazioni.js 1280" "impostazioni.html impostazioni.js 500" "bot.html bot.js 1280" "bot.html bot.js 500" "index.html tessera-in-alto.js" "index.html jwt-futuro.js" "index.html comuni-suggeriti.js" "index.html provincia-dalla-citta.js" "index.html caricamento-velo.js" "index.html caricamento-velo.js 500" "index.html menu.js 1280" "stagione.html menu.js 1280" "index.html menu.js 500" \
             "index.html bar-steady.js 1280" "admin.html bar-steady.js 1280" "stagione.html bar-steady.js 1280" \
             "index.html bar-steady.js 500" "social.html bar-steady.js 500" "stampe.html bar-steady.js 500" "stampe.html stampe-anteprima.js" "stampe.html stampe-club.js" "stampe.html stampe-club.js 500" "stampe.html stampe-club-errori.js" "stampe.html stampe-club-errori.js 500" "stampe.html stampe-campi.js" "stampe.html stampe-campi.js 500" "fogli.html fogli.js 1280" "fogli.html fogli.js 500" "fogli.html caricamento-fallito.js" "elenco.html elenco-indietro.js" \
             "index.html sci-club.js" "impostazioni.html impostazioni-sciclub.js 1280" "impostazioni.html impostazioni-sciclub.js 500" "riepilogo.html riepilogo-sciclub.js" "riepilogo.html riepilogo-offerte.js" \
             "index.html proiezioni-soci.js" "admin.html proiezioni-pagamenti.js" "social.html proiezioni-social.js" "social.html social-stella.js" "social.html social-quota.js" "social.html social-calendario.js 1280" "social.html social-calendario.js 500"; do
  read -r pagina script larghezza <<< "$prova"
  # Una copia della pagina per prova, accanto all'originale: i percorsi relativi restano giusti.
  copia="prova-${script%.js}${larghezza:+-$larghezza}.html"
  sed "s#<script src=\"https://cdn.jsdelivr.net/npm/@supabase/supabase-js@[^\"]*\"[^>]*></script>#<script src=\"fake-supabase.js\"></script><script src=\"$script\"></script>#" \
    "$TMP/$pagina" > "$TMP/$copia"
  if ! grep -q "fake-supabase.js" "$TMP/$copia"; then
    echo "$script: in $pagina non trovo lo script di supabase-js da sostituire"; falliti=1; continue
  fi
  # timeout: una pagina bloccata (ciclo infinito, Chrome appeso) non deve fermare il deploy.
  esito=$(timeout 90 "$CHROME" --headless=new --disable-gpu --no-sandbox --virtual-time-budget=8000 ${larghezza:+--window-size=$larghezza,1000} --dump-dom \
    "http://127.0.0.1:$PORTA/$copia" 2>/dev/null | grep -o "<title>RISULTATO[^<]*" | sed "s/<title>RISULTATO //")
  if [ -z "$esito" ]; then
    echo "$script${larghezza:+ ($larghezza px)}: nessun risultato (la pagina si è fermata prima?)"; falliti=1
  elif [[ "$esito" == *"=NO"* ]]; then
    echo "$script${larghezza:+ ($larghezza px)}: FALLITA: $esito"; falliti=1
  else
    echo "$script${larghezza:+ ($larghezza px)}: $esito"
  fi
done
exit "$falliti"
