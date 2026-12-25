#!/bin/bash
# Prueba el .dmg del Improvisador musical en un Mac (pensado para GitHub Actions).
#
#   bash mac/probar_en_mac.sh <Improvisador-musical-Mac.dmg> <carga.zip> <carpeta de prueba>
#
# Instala en modo de prueba (--prueba: nada fuera de la carpeta de prueba, Max no se
# descarga) con el Python OFICIAL de python.org, como lo haría el Mac de una persona sin
# Python, y revisa: firma de la app, instalador de Python (SHA-256 + firma), instalación
# completa (pip real desde PyPI, FluCoMa real desde GitHub), reinstalación con doble clic
# (open), pruebas del asistente, revisiones del lanzador, pruebas del motor (Node), prueba
# de humo de las ventanas y desinstalación. Termina con 1 si algo esencial falló.
set -uo pipefail

DMG="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
CARGA="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
PRUEBA="$3"
AQUI="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$PRUEBA"
PRUEBA="$(cd "$PRUEBA" && pwd)"
INSTALADA="$PRUEBA/inst"
MONTAJE="$PRUEBA/montaje"
RESUMEN="$PRUEBA/resumen.txt"
: > "$RESUMEN"
FALLOS=0
AVISOS=0

grupo() { echo "::group::$1"; }
fin() { echo "::endgroup::"; }
bien() { echo "✔ $1"; echo "BIEN   $1" >> "$RESUMEN"; }
mal() { echo "::error::$1"; echo "FALLA  $1" >> "$RESUMEN"; FALLOS=$((FALLOS + 1)); }
aviso() { echo "::warning::$1"; echo "AVISO  $1" >> "$RESUMEN"; AVISOS=$((AVISOS + 1)); }
limpiar() { hdiutil detach "$MONTAJE" -force >/dev/null 2>&1 || true; }
trap limpiar EXIT

# ---------------------------------------------------------------------------
grupo "1. Abrir el .dmg"
mkdir -p "$MONTAJE"
if hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$MONTAJE" "$DMG"; then
  bien "El .dmg se abre"
else
  mal "El .dmg no se abre"; fin; exit 1
fi
ls -la "$MONTAJE"
APP="$MONTAJE/Instalar Improvisador musical.app"
EJECUTABLE="$APP/Contents/MacOS/Instalar Improvisador musical"
[ -d "$APP" ] && bien "Trae «Instalar Improvisador musical.app»" || mal "Falta la app en el .dmg"
[ -f "$MONTAJE/Si no abre, lee esto.txt" ] && bien "Trae las instrucciones" || aviso "Faltan las instrucciones"
[ -f "$MONTAJE/.DS_Store" ] && bien "Ventana del .dmg con diseño (.DS_Store)" || aviso "El .dmg no tiene diseño de ventana (Finder no respondió al armarlo)"
fin

# ---------------------------------------------------------------------------
grupo "2. Firma de la app y Gatekeeper"
if codesign --verify --deep --strict --verbose=2 "$APP"; then
  bien "Firma ad hoc válida (codesign --verify --deep --strict)"
else
  mal "La firma de la app no es válida"
fi
file "$EJECUTABLE"
lipo -archs "$EJECUTABLE" | grep -qE "x86_64 arm64|arm64 x86_64" && bien "Ejecutable universal (Intel y Apple Silicon)" \
  || aviso "El ejecutable no es universal: $(lipo -archs "$EJECUTABLE" 2>&1)"
# Lo que verá una persona que lo descarga con el navegador (con «cuarentena»): se espera que
# Gatekeeper lo rechace por no estar notarizado, y que la persona use «Abrir igualmente».
COPIA="$PRUEBA/copia_cuarentena/Instalar Improvisador musical.app"
mkdir -p "$(dirname "$COPIA")"
ditto "$APP" "$COPIA"
xattr -w com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;" "$COPIA"
echo "spctl (con cuarentena, como tras descargarlo):"
spctl --assess --type execute -vv "$COPIA" 2>&1 | sed 's/^/  /'
echo "(esperado: «rejected»; la página explica «Privacidad y seguridad › Abrir igualmente»)"
rm -rf "$PRUEBA/copia_cuarentena"
fin

# ---------------------------------------------------------------------------
grupo "3. Instalador de Python (descarga, SHA-256 y firma de la PSF)"
if bash "$APP/Contents/Resources/principal.sh" --verificar-python; then
  bien "Instalador oficial de Python 3.12.10: tamaño, SHA-256 y firma correctos"
else
  mal "La comprobación del instalador de Python falló"
fi
fin

# ---------------------------------------------------------------------------
grupo "4. Instalación completa desde el .dmg (Python oficial, PyPI, FluCoMa)"
export IMPROVISADOR_PROBAR_PKG=1     # usa (o instala) el Python oficial, no el del runner
inicio=$(date +%s)
"$EJECUTABLE" --prueba "$INSTALADA" --sin-ventana --sin-max 2>&1 | tee "$PRUEBA/instalacion_1.log"
codigo=${PIPESTATUS[0]}
echo "Duración: $(( $(date +%s) - inicio )) s"
if [ "$codigo" = 0 ] && grep -q "^RESULTADO: bien" "$PRUEBA/instalacion_1.log"; then
  bien "Instalación en modo de prueba"
else
  mal "La instalación falló (código $codigo)"
fi
PY_OFICIAL="/Library/Frameworks/Python.framework/Versions/3.12/bin/python3"
[ -x "$PY_OFICIAL" ] && "$PY_OFICIAL" -c "import sys, tkinter; print('Python', sys.version.split()[0], 'Tk', tkinter.Tcl().eval('info patchlevel'))"
PY="$INSTALADA/Programa/entorno/bin/python3"
if [ -x "$PY" ]; then
  "$PY" -I -c "import numpy, sounddevice, soundfile, tkinter; print('numpy', numpy.__version__, '· sounddevice', sounddevice.__version__, '· soundfile', soundfile.__version__, '· PortAudio', sounddevice.get_portaudio_version()[1])" \
    && bien "Entorno propio con numpy, sounddevice y soundfile" || mal "El entorno de Python no importa los paquetes"
else
  mal "No se creó el entorno de Python"
fi
fin

# ---------------------------------------------------------------------------
grupo "5. Reinstalar con doble clic (open), conservando lo del usuario"
AJUSTES="$INSTALADA/Programa/panel/ajustes_panel.json"
GRABACION="$INSTALADA/Programa/avances/03_improvisador_libre/grabaciones/sesion de prueba.wav"
mkdir -p "$(dirname "$AJUSTES")"
echo '{"ajustes": {"prob": 55}}' > "$AJUSTES"
printf 'RIFF' > "$GRABACION"
echo '{"items": []}' > "$(dirname "$GRABACION")/toma_20260101_120000.json"
echo '{"ajustes": {"prob": 66}}' > "$INSTALADA/Programa/panel/ajustes_panel_2.json"
rm -f "$INSTALADA/resultado_instalacion.json"
open -W -n "$APP" --args --prueba "$INSTALADA" --sin-ventana --sin-max &
PID_OPEN=$!
for _ in $(seq 1 600); do
  kill -0 "$PID_OPEN" 2>/dev/null || break
  sleep 1
done
kill -0 "$PID_OPEN" 2>/dev/null && { kill "$PID_OPEN"; mal "La reinstalación con open no terminó en 10 minutos"; }
if [ -f "$INSTALADA/resultado_instalacion.json" ] && \
   "$PY_OFICIAL" -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(any(p['estado']=='falla' for p in d['pasos'].values()))" "$INSTALADA/resultado_instalacion.json"; then
  bien "Reinstalación abierta como una app (LaunchServices)"
else
  mal "La reinstalación abierta con open falló"
fi
grep -q '"prob": 55' "$AJUSTES" && grep -q '"prob": 66' "$INSTALADA/Programa/panel/ajustes_panel_2.json" && [ -f "$GRABACION" ] && bien "Se conservaron ajustes y grabaciones" \
  || mal "La reinstalación perdió ajustes o grabaciones"
fin

# ---------------------------------------------------------------------------
grupo "6. FluCoMa instalado"
FLU="$INSTALADA/Documentos/Max 9/Packages/FluidCorpusManipulation"
for objeto in fluid.mfcc~ fluid.pitch~ fluid.bufmfcc~ fluid.bufstats~; do
  binario="$FLU/externals/$objeto.mxo/Contents/MacOS/$objeto"
  if [ -f "$binario" ]; then
    echo "$objeto: $(lipo -archs "$binario" 2>&1)"
    codesign -dv "$FLU/externals/$objeto.mxo" 2>&1 | grep -E "Authority|TeamIdentifier|Signature" | sed 's/^/  /'
    if codesign --verify --strict "$FLU/externals/$objeto.mxo" 2>"$PRUEBA/codesign_$objeto.log"; then
      echo "  firma del paquete: válida"
    else
      echo "  firma del paquete: $(tr '\n' ' ' < "$PRUEBA/codesign_$objeto.log")"
    fi
  else
    mal "Falta $objeto en FluCoMa"
  fi
done
[ -f "$FLU/package-info.json" ] && grep '"version"' "$FLU/package-info.json"
xattr -r "$FLU" 2>/dev/null | grep -q quarantine && aviso "FluCoMa quedó con cuarentena" || bien "FluCoMa sin cuarentena"
fin

# ---------------------------------------------------------------------------
grupo "7. Revisiones del lanzador sobre la copia instalada"
"$PY_OFICIAL" - "$INSTALADA/resultado_instalacion.json" <<'FIN_PY'
import json, sys
d = json.load(open(sys.argv[1]))
for clave, r in d.get("revisiones", {}).items():
    print(f"[{r['estado']:5}] {r['nombre']}: {r['detalle']}")
# Todo en verde, sin ningún aviso: es lo que ve una persona recién instalada
esenciales = ("python", "paquetes", "archivos", "base", "timbre", "flucoma", "motor", "licencia")
malos = [c for c in esenciales if d.get("revisiones", {}).get(c, {}).get("estado") != "ok"]
malos += [c for c, r in d.get("revisiones", {}).items() if c != "max" and r["estado"] != "ok" and c not in malos]
if malos:
    print("No están en verde:", malos)
print("Max no se instala en la prueba: su revisión falla a propósito.")
sys.exit(1 if malos else 0)
FIN_PY
[ $? = 0 ] && bien "Lanzador: las 8 revisiones que no son Max, en verde y sin avisos" \
  || mal "Alguna revisión esencial del lanzador falló"
fin

# ---------------------------------------------------------------------------
grupo "8. Pruebas del motor (Node) en la copia instalada"
( cd "$INSTALADA/Programa" && node pruebas/probar_motor.js && node pruebas/probar_tomas.js && node pruebas/probar_instrumentos.js ) > "$PRUEBA/motor.log" 2>&1
codigo=$?
tail -3 "$PRUEBA/motor.log"
[ "$codigo" = 0 ] && bien "Motor: $(grep 'pruebas correctas' "$PRUEBA/motor.log" | tr '\n' ' ')" || mal "Las pruebas del motor fallaron"
fin

# ---------------------------------------------------------------------------
grupo "9. Pruebas del asistente (incluye enlaces simbólicos)"
PRUEBAS_ASIS="$PRUEBA/pruebas_asistente"
rm -rf "$PRUEBAS_ASIS"; mkdir -p "$PRUEBAS_ASIS"
cp "$APP/Contents/Resources/asistente_mac.py" "$APP/Contents/Resources/principal.sh" "$PRUEBAS_ASIS/"
unzip -q -o -j "$CARGA" "mac/probar_asistente_mac.py" -d "$PRUEBAS_ASIS"
if "$PY_OFICIAL" -I "$PRUEBAS_ASIS/probar_asistente_mac.py" > "$PRUEBA/pruebas_asistente.log" 2>&1; then
  bien "Pruebas del asistente: $(grep -E '^Ran ' "$PRUEBA/pruebas_asistente.log")"
else
  mal "Pruebas del asistente fallaron"
fi
tail -5 "$PRUEBA/pruebas_asistente.log"
grep -q "skipped" "$PRUEBA/pruebas_asistente.log" && aviso "Algunas pruebas del asistente se saltaron: $(grep -E '^OK|FAILED' "$PRUEBA/pruebas_asistente.log")"
fin

# ---------------------------------------------------------------------------
grupo "10. Prueba de humo: ventanas del lanzador y del panel"
# Sin Node en el PATH ni en sus carpetas habituales, como el Mac de una persona cualquiera
RUTA_SIN_NODE="/usr/bin:/bin:/usr/sbin:/sbin"
echo "node visible para el lanzador: $(PATH="$RUTA_SIN_NODE" command -v node || echo no)"
PATH="$RUTA_SIN_NODE" IMPROVISADOR_SIN_NODE=1 "$PY" -I "$AQUI/humo_ventanas.py" "$INSTALADA/Programa" "$PRUEBA" 2>&1 | tee "$PRUEBA/humo.log"
codigo=${PIPESTATUS[0]}
if [ "$codigo" = 0 ]; then
  grep -q "^OMITIDA" "$PRUEBA/humo.log" && aviso "Prueba de humo omitida: sin sesión gráfica" || bien "Lanzador y panel abren sus ventanas; atajos con Cmd"
else
  mal "La prueba de humo de las ventanas falló"
fi
fin

# ---------------------------------------------------------------------------
grupo "11. Aplicaciones creadas"
for app in "$INSTALADA/Aplicaciones/Improvisador musical.app" "$INSTALADA/Aplicaciones/Desinstalar Improvisador musical.app"; do
  if [ -d "$app" ]; then
    plutil -lint "$app/Contents/Info.plist" >/dev/null && bash -n "$app/Contents/Resources/principal.sh" \
      && file "$app/Contents/MacOS/"* | sed 's/^/  /' && bien "$(basename "$app") bien formada"
  else
    mal "No se creó $(basename "$app")"
  fi
done
plutil -p "$INSTALADA/Aplicaciones/Improvisador musical.app/Contents/Info.plist" | grep -E "Microphone|Documents|AppleEvents|Identifier" | sed 's/^/  /'
fin

# ---------------------------------------------------------------------------
grupo "12. Desinstalar"
"$PY_OFICIAL" -I "$INSTALADA/Programa/instalacion/asistente_mac.py" --desinstalar --prueba "$INSTALADA" --sin-ventana \
  | tee "$PRUEBA/desinstalacion.log"
if [ ! -e "$INSTALADA/Programa" ] && [ ! -e "$INSTALADA/Aplicaciones/Improvisador musical.app" ] && \
   [ ! -e "$FLU" ] && [ -f "$INSTALADA/Musica/Improvisador musical - grabaciones/sesion de prueba.wav" ] && [ -f "$INSTALADA/Musica/Improvisador musical - grabaciones/toma_20260101_120000.json" ]; then
  bien "Desinstalación: quitó programa, apps y FluCoMa; guardó la grabación en Música"
else
  mal "La desinstalación dejó restos o perdió la grabación"
fi
fin

echo
echo "================ RESUMEN ================"
cat "$RESUMEN"
echo "Fallas: $FALLOS · Avisos: $AVISOS"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## Instalador para Mac"
    echo '```'
    cat "$RESUMEN"
    echo '```'
    echo "Fallas: $FALLOS · Avisos: $AVISOS"
  } >> "$GITHUB_STEP_SUMMARY"
fi
[ "$FALLOS" = 0 ]
