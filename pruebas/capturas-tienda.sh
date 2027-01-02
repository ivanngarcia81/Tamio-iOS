#!/bin/zsh
# Genera el juego de capturas de la ficha de App Store, en el SIMULADOR.
#
# Uso:  pruebas/capturas-tienda.sh telefono|ipad [en] [--limpio]
#
# Sale en  docs/capturas-tienda/<telefono|ipad>/NN-nombre.png, y con `en` en
# docs/capturas-tienda/<telefono|ipad>-en/: el juego de la localización en-US,
# con la maqueta en inglés, que es «New Life Church» como la iglesia del
# revisor de Apple.
#
# ── Por qué una copia y no el repo ──────────────────────────────────────────
# Hacen falta dos cambios que NO pueden quedarse en el repo:
#
#   1. `ModoRevision.activada = true`, o la app abre en la pantalla de acceso:
#      el simulador no tiene sesión (el llavero del aparato no viaja aquí).
#   2. **El aviso naranja de modo revisión, apagado.** Va fijo en lo alto de
#      TODAS las pantallas —a propósito: un modo que salta la autenticación no
#      puede ser invisible— y saldría en las diez capturas de la ficha.
#
# El segundo es el que importa y es el que se olvida: encender el modo revisión
# sin apagar el aviso da diez capturas perfectas con una franja naranja que dice
# "datos de ejemplo" encima. Por eso el parche de abajo FALLA si no encuentra
# su texto, en vez de seguir: un `sed` que no casa no dice nada, y el fallo
# aparece ocho minutos después, en el PNG.
#
# Y por eso también el repo se queda limpio: `git status` después de esto no
# enseña nada, así que no hay forma de subir el modo revisión encendido.
set -e

# **Un cerrojo, por lo mismo que `aparato.sh`.** Las dos corridas —teléfono e
# iPad— comparten la misma copia y el mismo log, así que lanzar la segunda sin
# esperar a la primera deja a las dos revueltas: el `rsync --delete` le quita
# los archivos a la que está compilando y el capturador de una fotografía el
# simulador de la otra. Allí costó media hora el 12-sep; aquí saldría en los
# PNG, que es peor porque se ve tarde.
CERROJO="${TMPDIR:-/tmp}/tamio-tienda.lock"
if ! /bin/mkdir "$CERROJO" 2>/dev/null; then
  echo "!! ya hay una corrida de capturas en marcha (cerrojo: $CERROJO)." >&2
  echo "   Espera a que acabe, o bórralo si quedó huérfano." >&2
  exit 75
fi
trap '/bin/rmdir "$CERROJO" 2>/dev/null' EXIT

QUE="${1:?telefono o ipad}"
LIMPIO=0; IDIOMA=es
for a in "${@:2}"; do
  case "$a" in
    --limpio) LIMPIO=1 ;;
    en)       IDIOMA=en ;;
    *) echo "!! argumento desconocido: $a" >&2; exit 2 ;;
  esac
done

REPO="${0:A:h:h}"
COPIA="${TMPDIR:-/tmp}/tamio-tienda"
DEST="$REPO/docs/capturas-tienda/$QUE"
[[ "$IDIOMA" == en ]] && DEST="$DEST-en"

case "$QUE" in
  telefono) SIM="iPhone 17 Pro Max"; PRUEBA="testTelefono"; ROTAR=no ;;
  ipad)     SIM="iPad Pro 13-inch (M5)"; PRUEBA="testIPad"; ROTAR=no ;;
  *) echo "!! primer argumento: telefono o ipad" >&2; exit 2 ;;
esac

# El simulador se busca por nombre, y hay más de uno con el mismo nombre en
# runtimes distintos. Se coge el primero disponible y se dice cuál, que si no
# se pasa media hora mirando por qué la captura es de otra pantalla.
# `TAMIO_SIM_UDID` elige uno concreto: el «iPhone 17 Pro Max» de fábrica lo
# usan también otras apps (el 6-nov salió «◀ Chirogra» en la barra de estado).
UDID=${TAMIO_SIM_UDID:-$(xcrun simctl list devices available \
       | grep -F "$SIM (" | head -1 | sed -E 's/.*\(([-0-9A-F]{36})\).*/\1/')}
[[ -n "$UDID" ]] || { echo "!! no hay simulador «$SIM»" >&2; exit 1; }
echo "--- simulador: $SIM  $UDID"

# ── La copia ────────────────────────────────────────────────────────────────
if (( LIMPIO )) || [[ ! -d "$COPIA" ]]; then
  echo "--- copia NUEVA en $COPIA"; rm -rf "$COPIA"; mkdir -p "$COPIA"
else
  echo "--- REUTILIZANDO $COPIA (--limpio para rehacerla)"
fi
rsync -a --delete \
      --exclude .git --exclude Tamio.xcodeproj --exclude 'DerivedData*' \
      --exclude '.build/' --exclude '*.xcresult' --exclude 'prueba.log' \
      --exclude 'docs/capturas-tienda' \
      "$REPO/" "$COPIA/"

python3 - "$COPIA" <<'PY'
import sys, pathlib
copia = pathlib.Path(sys.argv[1])

def parchar(rel, viejo, nuevo, porque):
    f = copia / rel
    s = f.read_text()
    if viejo not in s:
        sys.exit(f"!! el parche de «{porque}» no encontró su texto en {rel}.\n"
                 f"   Se para aquí a propósito: seguir daría capturas mudas.\n"
                 f"   Buscaba: {viejo!r}")
    f.write_text(s.replace(viejo, nuevo, 1))
    print(f"    parchado en la copia: {porque}")

parchar("Tamio/Support/ModoRevision.swift",
        "private static let activada = false",
        "private static let activada = true",
        "modo revisión encendido")

parchar("Tamio/Views/RootView.swift",
        '        if ModoRevision.sinLogin {\n            Text(L.t("MODO REVISIÓN',
        '        if false {  // capturas-tienda.sh\n            Text(L.t("MODO REVISIÓN',
        "aviso naranja apagado")

# El nombre de Iván no sale en la ficha, como en el manual: «Abel Ramos».
for f in (copia / "Tamio/Data").glob("*.swift"):
    s = f.read_text()
    if "Iván García" in s: f.write_text(s.replace("Iván García", "Abel Ramos"))
parchar("Tamio/Support/SesionSupabase.swift",
        'Perfil(nombre: "Iván García", correo: "ig07644@gmail.com",',
        'Perfil(nombre: "Abel Ramos", correo: "pastor@newlifechurch.org",',
        "perfil de ejemplo")

# **La maqueta tiene sus movimientos en octubre y noviembre de 2026.** Sacadas
# en enero, Inicio sale en $0.00 y las actas con fecha de agosto que viene. En
# la copia, «hoy» es el viernes 6 de noviembre de 2026 por la mañana.
import re
for f in (copia / "Tamio").rglob("*.swift"):
    s = f.read_text(); n = re.sub(r"\bDate\(\)", "Date.deMuestra", s)
    n = re.sub(r"isDateInToday\(([^()]*)\)", r"isDate(\1, inSameDayAs: .deMuestra)", n)
    n = re.sub(r"isDateInYesterday\(([^()]*)\)", r"isDate(\1, inSameDayAs: Date.deMuestra.addingTimeInterval(-86400))", n)
    if n != s: f.write_text(n)
f = copia / "Tamio/Support/ModoRevision.swift"
f.write_text(f.read_text() + """
extension Date {
    private static let arranque = Date(timeIntervalSinceNow: 0)
    private static let muestra = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 9, minute: 41))!
    static var deMuestra: Date { muestra.addingTimeInterval(Date(timeIntervalSinceNow: 0).timeIntervalSince(arranque)) }
}
""")
print("    parchado en la copia: hoy es 6 de noviembre de 2026")
PY

python3 "$REPO/pruebas/aparato_yaml.py" "$COPIA/project.yml"
cd "$COPIA"
xcodegen generate

# ── El simulador ────────────────────────────────────────────────────────────
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
# La barra de estado de fábrica enseña la hora real y la batería del Mac. No es
# motivo de rechazo, pero una ficha con "3:47 · 23%" se ve a la primera.
# El iPad enseña también el día: el mismo viernes 6 de noviembre de la copia. Dos
# rarezas del simulador (iOS 27): solo acepta la hora en UTC con milésimas, y la
# primera fecha que se fija sale con el día de la semana cambiado («Mon Nov 6»);
# la segunda ya no. Con 2020, que también cayó en viernes, sale bien.
for DIA in 2020-11-03 2020-11-06; do
  HORA=$(date -u -r "$(date -j -f '%Y-%m-%d %H:%M:%S' "$DIA 09:41:00" +%s)" +%Y-%m-%dT%H:%M:%S.000Z)
  [[ "$QUE" == telefono ]] && HORA="9:41"
  xcrun simctl status_bar "$UDID" override \
    --time "$HORA" --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiMode active --wifiBars 3 \
    --dataNetwork wifi || echo "!! la barra de estado no se pudo fijar" >&2
  sleep 2
done
xcrun simctl ui "$UDID" appearance light 2>/dev/null || true

# ── La corrida ──────────────────────────────────────────────────────────────
rm -rf "$COPIA/tienda.xcresult"
LOG="$COPIA/tienda.log"; : > "$LOG"
mkdir -p "$DEST"

# El capturador va POR DETRÁS y mira el log: arranca antes que xcodebuild, o se
# pierde las primeras marcas. Y `xcodebuild` no se pasa por una tubería: el
# código de salida pasaría a ser el del último comando y una compilación
# fallida saldría como éxito.
"$REPO/pruebas/capturar.sh" "$UDID" "$LOG" "$DEST" "$ROTAR" &
CAP=$!

set +e
# `TEST_RUNNER_IDIOMA` llega a la prueba como `IDIOMA`.
TEST_RUNNER_IDIOMA="$IDIOMA" xcodebuild test -scheme Tamio -destination "id=$UDID" \
  -only-testing:"PruebasUIAparato/CapturasTienda/$PRUEBA" \
  -resultBundlePath "$COPIA/tienda.xcresult" > "$LOG" 2>&1
EXIT=$?
set -e
wait $CAP 2>/dev/null || true

xcrun simctl status_bar "$UDID" clear 2>/dev/null || true

echo "--- exit $EXIT · log: $LOG"
/usr/bin/grep -E "TEST BUILD (SUCCEEDED|FAILED)|Executed [0-9]+ test|error:|!! " "$LOG" \
  | sort -u | head -30
echo "--- capturas en $DEST"
ls -1 "$DEST" 2>/dev/null | sed 's/^/    /'
exit $EXIT
