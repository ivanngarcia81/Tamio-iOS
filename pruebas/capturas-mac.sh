#!/bin/zsh
# Las diez capturas de la ficha del Mac, con la maqueta, en una ventana de 1440×900.
#
# Uso:  pruebas/capturas-mac.sh en|es
#       TAMIO_MUESTRA=/ruta/Tamio.app pruebas/capturas-mac.sh en   (sin volver a compilar)
#
# Sale en docs/capturas-tienda/mac-en/ o docs/capturas-tienda/mac/. En una pantalla
# retina los PNG son de 2880×1800, y en una 1x de 1440×900: la tienda acepta los dos.
#
# **Ocupa el ratón y el teclado un par de minutos.** No se puede usar el Mac mientras.
#
# ── Por qué una copia y no la app instalada ────────────────────────────────
# Hasta la 1.3 se usaba la de /Applications. Ya no sirve: hace falta que «hoy» sea el
# 6 de noviembre de 2026 y que no salga el nombre de Iván (`muestra.py`), y eso no puede
# quedarse en el repo. La copia lleva además OTRO identificador, `church.tamio.muestra`:
# ni comparte preferencias ni llavero con el Tamio de quien la corre, ni hay que cerrárselo.
# Va sin los dominios asociados, que exigirían dar de alta ese identificador en Apple.
#
# Lo que hay que saber:
# - La ventana se coloca en {100, 60}. Las filas de la barra lateral sin atajo (Cierre de
#   mes, Cartas, Agenda) se clican por POSICIÓN, con los dos grupos desplegados y con
#   Fondos a la vista, que lo enciende el caso del cierre. Si la barra gana o pierde una
#   fila, hay que mirarlas otra vez: el nombre de ventana que se imprime delata el fallo.
# - System Events confunde los procesos que se llaman «Tamio» (el instalado, un
#   simulador): se le habla por su PID.
# - Ingresos, Depósitos, Membresía y Cartas eligen una fila: sin ella el inspector dice «Nada
#   seleccionado» y la hoja de la carta sale vacía.
set -e
IDI=${1:?es o en}
REPO="${0:A:h:h}"
DEST="$REPO/docs/capturas-tienda/mac"; [[ $IDI == en ]] && DEST=$DEST-en

APP=$TAMIO_MUESTRA
if [[ -z $APP ]]; then
  COPIA="${TMPDIR:-/tmp}/tamio-mac-muestra"; mkdir -p "$COPIA"
  rsync -a --delete --exclude .git --exclude 'DerivedData*' --exclude docs --exclude build \
        --exclude '*.xcresult' "$REPO/" "$COPIA/"
  python3 "$REPO/pruebas/muestra.py" "$COPIA"
  sed -i '' 's/PRODUCT_BUNDLE_IDENTIFIER = church.tamio.native;/PRODUCT_BUNDLE_IDENTIFIER = church.tamio.muestra;/' \
      "$COPIA/Tamio.xcodeproj/project.pbxproj"
  plutil -remove 'com\.apple\.developer\.associated-domains' "$COPIA/Config/TamioMac.entitlements"
  echo "--- compilando la copia"
  xcodebuild -project "$COPIA/Tamio.xcodeproj" -scheme TamioMac -configuration Debug \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$COPIA-dd" build > "$COPIA.log" 2>&1 \
    || { echo "!! no compila: $COPIA.log" >&2; grep "error:" "$COPIA.log" | sort -u | head >&2; exit 1; }
  APP="$COPIA-dd/Build/Products/Debug/Tamio.app"
fi
# La ruta REAL: $TMPDIR es un enlace (/var → /private/var) y acaba en barra, y con la
# ruta tal cual `pgrep -f` no encuentra el proceso.
APP=${APP:A}
# Si esto no es la copia, sería el Tamio de verdad: no se abre ni se cierra.
[[ $(defaults read "$APP/Contents/Info" CFBundleIdentifier) == church.tamio.muestra ]] \
  || { echo "!! $APP no es la copia de muestra" >&2; exit 1; }
set +e

mkdir -p $DEST; rm -f $DEST/*.png(N)
if [[ $IDI == en ]]; then A=(-prefs.idioma ingles -AppleLanguages "(en-US)" -AppleLocale en_US)
else A=(-prefs.idioma espanol -AppleLanguages "(es-MX)" -AppleLocale es_MX); fi
cerrar(){ pkill -f "$APP/Contents/MacOS/Tamio"; for i in {1..15}; do pgrep -f "$APP/Contents/MacOS/Tamio" >/dev/null || break; sleep 1; done; }
cerrar
caffeinate -d -u -t 300 &
CAF=$!
# En claro, como las de iOS, y sin la barra de desplazamiento que macOS deja fija con ratón.
open -n -a "$APP" --args -modoRevision YES -modoRevision.cierre listo -bloqueo.biometrico NO \
  -prefs.bienvenidaVista YES -prefs.tema claro -AppleShowScrollBars WhenScrolling $A
for i in {1..20}; do PID=$(pgrep -f "$APP/Contents/MacOS/Tamio"); [[ -n $PID ]] && break; sleep 1; done
# **Sin ventana propia no se toca nada.** El 1-ene no encontró la suya y siguió: los clics
# fueron al escritorio y abrieron la app Casa.
parar(){ echo "!! $1: se para sin tocar nada más" >&2; cerrar; kill $CAF 2>/dev/null; exit 1; }
[[ $PID == <-> ]] || parar "no encuentro el proceso de la copia"
PROC="(first process whose unix id is $PID)"
for i in {1..40}; do osascript -e "tell application \"System Events\" to tell $PROC to count windows" 2>/dev/null | grep -q '^[1-9]' && break; sleep 1; done
sleep 4
osascript -e "tell application \"System Events\" to tell $PROC to set position of window 1 to {100, 60}" -e "tell application \"System Events\" to tell $PROC to set size of window 1 to {1440, 900}"
delante(){ [[ $(osascript -e "tell application \"System Events\" to get frontmost of $PROC" 2>/dev/null) == true ]]; }
# Se trae delante y se COMPRUEBA antes de cada tecla y cada clic.
frente(){ osascript -e "tell application \"System Events\" to set frontmost of $PROC to true" >/dev/null; sleep 0.3
  delante || parar "la ventana no está delante"
  [[ $(osascript -e "tell application \"System Events\" to tell $PROC to get position of window 1") == "100, 60" ]] || parar "la ventana no está en su sitio"; }
tk(){ frente; osascript -e "tell application \"System Events\" to keystroke \"$1\" using command down" >/dev/null; }
clic(){ frente; ~/.claude/herramientas/clic $1 $2 >/dev/null; sleep 1; }
tk 1; sleep 1
# El inspector, abierto como columna (a 1440 cabe).
# El menú se llama «View» o «Visualización» según el idioma.
for menu in View Visualización; do
  osascript -e "tell application \"System Events\" to tell $PROC to get name of every menu item of menu \"$menu\" of menu bar 1" 2>/dev/null \
    | grep -qE 'Show inspector|Mostrar inspector' && { tk i; sleep 1; }
done
foto(){ osascript -e "tell application \"System Events\" to tell $PROC to set size of window 1 to {1440, 900}" >/dev/null; sleep 2.5
  n=$(osascript -e "tell application \"System Events\" to tell $PROC to get name of window 1"); echo "$1 · $n"
  # Si otra app se puso delante, la foto sería de ella.
  delante || parar "$1"
  screencapture -x -o -R 100,60,1440,900 $DEST/$1.png; }
tk 1; foto 01-inicio
tk 2; sleep 1.5; clic 700 286; foto 02-ingresos
clic 180 456; foto 03-cierre-de-mes
tk 6; sleep 1.5; clic 700 271; foto 04-depositos
tk 5; foto 05-reportes
tk 7; foto 06-por-revisar
tk 8; sleep 1.5; clic 550 510; foto 07-membresia
tk 9; foto 08-actas
clic 180 675; sleep 1; clic 421 192; foto 09-cartas
# Sin inspector: con él las casillas del mes cortan los nombres.
clic 180 706; tk i; foto 10-agenda
cerrar; kill $CAF 2>/dev/null
sips -g pixelWidth -g pixelHeight $DEST/01-inicio.png | tail -2
