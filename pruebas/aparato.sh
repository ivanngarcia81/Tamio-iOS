#!/bin/zsh
# Monta la COPIA con la que se corren las pruebas EN EL APARATO, y las lanza.
#
# Por que una copia: el `.pbxproj` de este repo esta editado a mano y NO declara
# los paquetes SPM (§2.1 del traspaso). Correr `xcodegen` aqui borraria GRDB y
# Supabase del proyecto. Asi que se genera un proyecto aparte y el repo no se
# toca nunca.
#
# Por que el bundle id REAL (`church.tamio.native`) y no uno propio: en un
# aparato fisico el llavero NO se comparte entre apps, al contrario que en el
# simulador. Con un id propio la copia arranca en la pantalla de acceso y sin
# datos, y las pruebas que necesitan sesion no prueban nada. El precio es que la
# copia PISA la app instalada: hacer el respaldo antes.
#
# Uso:  pruebas/aparato.sh [--limpio] <UDID-hardware> [-only-testing:PruebasUIAparato/Clase]
#
# El UDID de hardware es el de la columna Identifier de `devicectl list devices`
# para la fila `physical`. NO es el mismo que el `--device` de `devicectl`, que
# es otro identificador del mismo aparato. Y cuidado: hay un SIMULADOR llamado
# igual que el telefono, asi que por nombre se coge el equivocado.
#
# `--limpio` rehace la copia desde cero. Sin ella se REUTILIZA: se sincroniza
# encima y se conservan el `.build` de SPM y el DerivedData de la copia, que es
# lo que se lleva casi todos los minutos. Rehacerla de cero en cada vuelta
# cuesta ~8 min por corrida y no hace falta cuando lo único que cambió es una
# prueba. Con `--limpio` cuando se toque el `project.yml`, un paquete, o cuando
# algo huela a caché.
set -e

# **Un cerrojo, porque dos corridas se pisan de verdad.** Comparten la copia, el
# log y el aparato: lanzar una segunda mientras la primera corre deja a las dos
# con «Executed 0 tests» y un log que es de la otra. Pasó el 12-sep y costó
# media hora de diagnóstico sobre resultados que no eran del código que creía
# estar midiendo.
CERROJO="${TMPDIR:-/tmp}/tamio-aparato.lock"
if ! /bin/mkdir "$CERROJO" 2>/dev/null; then
  echo "!! ya hay una corrida en marcha (cerrojo: $CERROJO)." >&2
  echo "   Espera a que termine, o bórralo si quedó huérfano." >&2
  exit 75
fi
trap '/bin/rmdir "$CERROJO" 2>/dev/null' EXIT

LIMPIO=0
if [[ "$1" == "--limpio" ]]; then LIMPIO=1; shift; fi
UDID="${1:?falta el UDID de hardware (devicectl list devices, fila physical)}"
shift
# **Nunca contra la iglesia del revisor de Apple.** Las pruebas escriben en la
# iglesia que tenga abierta el aparato, y entre el 21 y el 23-sep la suite
# corrió con la sesión del revisor: su iglesia amaneció con gastos de $1.23,
# un aportante con emojis y la ficha de otra iglesia encima. Se mira qué
# iglesia tiene la sesión y, si es la suya, no se corre nada.
IGLESIA_REVISOR="809d3b50-810f-433b-a0d2-f3413ca49637"
PREFS_APARATO="${TMPDIR:-/tmp}/tamio-aparato-prefs.plist"
rm -f "$PREFS_APARATO"
if xcrun simctl list devices | /usr/bin/grep -q "$UDID"; then
  # Sin la app instalada `simctl` sale con error, y con `set -e` la asignación
  # cortaba el guion en seco (exit 149, sin una línea): mismo caso que el `cp`.
  CONT=$(xcrun simctl get_app_container "$UDID" church.tamio.native data 2>/dev/null) || true
  # `|| true`: un simulador sin preferencias todavía (app recién instalada) no
  # tiene el plist, y con `set -e` el `cp` fallido cortaba el guion en seco,
  # sin una línea de salida y con exit 1.
  [[ -n "$CONT" ]] && cp "$CONT/Library/Preferences/church.tamio.native.plist" "$PREFS_APARATO" 2>/dev/null || true
else
  xcrun devicectl device copy from --device "$UDID" --domain-type appDataContainer \
    --domain-identifier church.tamio.native \
    --source Library/Preferences/church.tamio.native.plist \
    --destination "$PREFS_APARATO" >/dev/null 2>&1
fi
# Sin plist no hay sesión que mirar. Y PlistBuddy, ante un archivo que no
# existe, escribe «File Doesn't Exist» en la SALIDA y sale con error: con
# `set -e` eso cortaba el guion, y sin el `-f` ese texto pasaba por iglesia.
IGLESIA_APARATO=""
[[ -f "$PREFS_APARATO" ]] && IGLESIA_APARATO=$(/usr/libexec/PlistBuddy -c "Print :sesion.perfil.churchId" "$PREFS_APARATO" 2>/dev/null || true)
if [[ "$IGLESIA_APARATO" == "$IGLESIA_REVISOR" ]]; then
  echo "!! el aparato tiene abierta la iglesia del REVISOR DE APPLE ($IGLESIA_REVISOR)." >&2
  echo "   Las pruebas escribirían en ella. Cierra esa sesión y entra con la iglesia de prueba." >&2
  exit 78
fi
echo "--- iglesia del aparato: ${IGLESIA_APARATO:-sin sesión o sin app}"

REPO="${0:A:h:h}"
COPIA="${TMPDIR:-/tmp}/tamio-aparato"

if (( LIMPIO )) || [[ ! -d "$COPIA" ]]; then
  echo "--- copia NUEVA en $COPIA"
  rm -rf "$COPIA"; mkdir -p "$COPIA"
else
  echo "--- REUTILIZANDO la copia de $COPIA (usa --limpio para rehacerla)"
fi
# `--delete` para que un archivo borrado en el repo no siga vivo en la copia y
# se compile a la espalda de uno. Se protegen lo generado y lo descargado.
rsync -a --delete \
      --exclude .git --exclude Tamio.xcodeproj --exclude 'DerivedData*' \
      --exclude 'Tamio.xcodeproj/' --exclude '.build/' --exclude '*.xcresult' \
      --exclude '/build/' \
      --exclude 'prueba.log' \
      "$REPO/" "$COPIA/"

python3 "$REPO/pruebas/aparato_yaml.py" "$COPIA/project.yml"

cd "$COPIA"
xcodegen generate      # en la COPIA, nunca en el repo

# NO pasar xcodebuild por un grep ni por un tail: el codigo de salida pasa a ser
# el del ultimo comando de la tuberia. Una compilacion fallida da "exit 0" y las
# pruebas corren con el paquete VIEJO. Se redirige a un archivo y se confirma el
# `TEST BUILD SUCCEEDED` aparte.
LOG="$COPIA/prueba.log"
# `xcodebuild` se niega a pisar un `.xcresult` que ya existe —"Existing file at
# -resultBundlePath"—, y al reutilizar la copia el de la vuelta anterior sigue
# ahí. Se borra aquí y no con el `--delete` del rsync, porque el rsync lo
# protege a propósito: si la corrida falla, el bundle de la anterior es lo único
# que queda para mirar.
rm -rf "$COPIA/resultado.xcresult"
set +e
xcodebuild test -scheme Tamio -destination "id=$UDID" \
  -allowProvisioningUpdates -resultBundlePath "$COPIA/resultado.xcresult" \
  "$@" > "$LOG" 2>&1
EXIT=$?
set -e

echo "--- exit $EXIT"
echo "--- log:       $LOG"
echo "--- resultado: $COPIA/resultado.xcresult"
# Contar las pruebas EJECUTADAS, no fiarse del "passed": un `-only-testing` que
# no casa con ninguna clase se salta en silencio.
/usr/bin/grep -E "TEST BUILD (SUCCEEDED|FAILED)|Executed [0-9]+ test|Testing failed|error:|QA-" "$LOG" \
  | sort -u | head -60
exit $EXIT
