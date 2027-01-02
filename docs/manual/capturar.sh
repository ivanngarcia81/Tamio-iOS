#!/bin/zsh
# Saca capturas para el manual en el SIMULADOR, con la maqueta.
#
# Uso:  docs/manual/capturar.sh telefono|ipad <prueba> [es|en]
#   p. ej.  docs/manual/capturar.sh ipad testManualIPad en
#
# Las pruebas viven en docs/manual/PruebasDelManual.swift. Salen en
# $TMPDIR/tamio-manual/<telefono|ipad>/<nombre de la parada>.png, a tamaño de
# pantalla (iPhone 17 Pro Max 1320×2868, iPad Pro 13 2752×2064).
#
# Como `pruebas/capturas-tienda.sh`, trabaja sobre una COPIA del repo con tres
# parches que no pueden quedarse en él: el modo revisión encendido, el aviso
# naranja apagado y el perfil de ejemplo con un nombre que no es el de Iván
# («Abel Ramos», como en el resto del manual: su nombre y su correo no salen en
# ninguna captura).
set -e
QUE=${1:?telefono o ipad}; PRUEBA=${2:?nombre de la prueba}; IDIOMA=${3:-en}
REPO="${0:A:h:h:h}"
BASE="${TMPDIR:-/tmp}/tamio-manual"
COPIA="$BASE/copia"; DEST="$BASE/$QUE"
case "$QUE" in
  telefono) SIM="iPhone 17 Pro Max" ;;
  ipad)     SIM="iPad Pro 13-inch (M5)" ;;
  *) echo "!! primer argumento: telefono o ipad" >&2; exit 2 ;;
esac
# `TAMIO_SIM_UDID` elige uno concreto, como en `capturas-tienda.sh`.
UDID=${TAMIO_SIM_UDID:-$(xcrun simctl list devices available | grep -F "$SIM (" | head -1 | sed -E 's/.*\(([-0-9A-F]{36})\).*/\1/')}
[[ -n "$UDID" ]] || { echo "!! no hay simulador «$SIM»" >&2; exit 1; }
echo "--- simulador: $SIM  $UDID"

mkdir -p "$COPIA"
rsync -a --delete --exclude .git --exclude Tamio.xcodeproj --exclude 'DerivedData*' \
  --exclude '.build/' --exclude '*.xcresult' --exclude 'docs/capturas-tienda' "$REPO/" "$COPIA/"
python3 - "$COPIA" "$REPO/docs/manual/PruebasDelManual.swift" <<'PY'
import sys, pathlib
c = pathlib.Path(sys.argv[1])
def parchar(rel, viejo, nuevo):
    f = c / rel; s = f.read_text()
    if viejo not in s: sys.exit(f"!! el parche no casa en {rel}: {viejo!r}")
    f.write_text(s.replace(viejo, nuevo, 1))
parchar("Tamio/Support/ModoRevision.swift",
        "private static let activada = false", "private static let activada = true")
parchar("Tamio/Views/RootView.swift",
        '        if ModoRevision.sinLogin {\n            Text(L.t("MODO REVISIÓN',
        '        if false {\n            Text(L.t("MODO REVISIÓN')
parchar("Tamio/Support/SesionSupabase.swift",
        'Perfil(nombre: "Iván García", correo: "ig07644@gmail.com",',
        'Perfil(nombre: "Abel Ramos", correo: "pastor@newlifechurch.org",')
# El tesorero de la iglesia de ejemplo también se llama como Iván, y firma los
# papeles (el comprobante de donativo entregado, 3-nov): otro nombre en la copia.
parchar("Tamio/Data/ConfiguracionIglesiaRepository.swift",
        'tesoreroNombre: "Iván García",', 'tesoreroNombre: "Samuel Ortiz",')
# Y en el resto de la maqueta (quién capturó, quién firma el cierre) es «Abel Ramos».
for f in (c / "Tamio/Data").glob("*.swift"):
    s = f.read_text()
    if '"Iván García"' in s or "· Iván García" in s: f.write_text(s.replace("Iván García", "Abel Ramos"))
# Las pruebas del manual, pegadas al final de CapturasTienda (cierran su llave).
extra = pathlib.Path(sys.argv[2]).read_text()
extra = extra[extra.index("    // MARK: - Manual"):]
f = c / "pruebas/CapturasTiendaUITests.swift"; s = f.read_text().rstrip()
assert s.endswith("}")
f.write_text(s[:-1] + extra)
PY
python3 "$REPO/pruebas/aparato_yaml.py" "$COPIA/project.yml"
cd "$COPIA" && xcodegen generate >/dev/null

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiMode active --wifiBars 3 --dataNetwork wifi 2>/dev/null || true
xcrun simctl ui "$UDID" appearance light 2>/dev/null || true

LOG="$BASE/$QUE.log"; : > "$LOG"; mkdir -p "$DEST"; rm -rf "$BASE/manual.xcresult"
"$REPO/pruebas/capturar.sh" "$UDID" "$LOG" "$DEST" no &
CAP=$!
set +e
TEST_RUNNER_IDIOMA="$IDIOMA" xcodebuild test -scheme Tamio -destination "id=$UDID" \
  -derivedDataPath "$BASE/dd" -only-testing:"PruebasUIAparato/CapturasTienda/$PRUEBA" \
  -resultBundlePath "$BASE/manual.xcresult" > "$LOG" 2>&1
EXIT=$?
set -e
wait $CAP 2>/dev/null || true
xcrun simctl status_bar "$UDID" clear 2>/dev/null || true
grep -E "TEST (SUCCEEDED|FAILED)|error:|>>>|!! " "$LOG" | sort -u | head -20
echo "--- capturas en $DEST"; ls -1 "$DEST" | sed 's/^/    /'
exit $EXIT
