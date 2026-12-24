#!/bin/bash
# Arma «Improvisador-musical-Mac.dmg» a partir de la carga útil hecha en Windows.
#
#   bash mac/armar_dmg.sh <Improvisador-musical-Mac-carga.zip> <carpeta de salida>
#
# Necesita macOS con las herramientas de Xcode (clang, codesign, hdiutil); los Mac de
# GitHub Actions las traen. Pasos: extraer (ditto conserva los permisos Unix del zip),
# compilar el ejecutable universal de las .app, firmar ad hoc, preparar la ventana del .dmg
# (fondo, posiciones, icono del volumen) y comprimir.
set -euo pipefail

CARGA="$1"
SALIDA="$2"
VOLUMEN="Improvisador musical"
NOMBRE_DMG="Improvisador-musical-Mac.dmg"
NOMBRE_APP="Instalar Improvisador musical.app"
INSTRUCCIONES="Si no abre, lee esto.txt"

TRABAJO="$(mktemp -d)"
mkdir -p "$SALIDA"
SALIDA="$(cd "$SALIDA" && pwd)"
trap 'hdiutil detach "/Volumes/$VOLUMEN" -force >/dev/null 2>&1 || true' EXIT

grupo() { echo "::group::$1"; }
fin() { echo "::endgroup::"; }

grupo "Extraer la carga útil"
ditto -x -k "$CARGA" "$TRABAJO/carga"
APP="$TRABAJO/carga/$NOMBRE_APP"
EJECUTABLE="$APP/Contents/MacOS/Instalar Improvisador musical"
for f in "$EJECUTABLE" "$APP/Contents/Resources/principal.sh"; do
  if [ ! -x "$f" ]; then
    echo "::error::Sin permiso de ejecución tras extraer: $f"
    exit 1
  fi
done
ls -la "$APP/Contents" "$APP/Contents/MacOS" "$APP/Contents/Resources"
plutil -lint "$APP/Contents/Info.plist"
bash -n "$APP/Contents/Resources/principal.sh"
echo "Permisos y Info.plist correctos"
fin

grupo "Compilar el ejecutable universal (arm64 + x86_64)"
clang -arch arm64 -arch x86_64 -mmacosx-version-min=10.13 -Os -Wall -Wextra -Werror \
  -o "$TRABAJO/arranque" "$TRABAJO/carga/mac/arranque_app.c"
lipo -archs "$TRABAJO/arranque"
install -m 755 "$TRABAJO/arranque" "$EJECUTABLE"
# el asistente lo copia como ejecutable de «Improvisador musical.app»
install -m 755 "$TRABAJO/arranque" "$APP/Contents/Resources/arranque_app"
fin

grupo "Firmar ad hoc"
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv "$APP" 2>&1 | sed 's/^/  /'
fin

grupo "Contenido del .dmg"
ESCENA="$TRABAJO/dmg"
mkdir -p "$ESCENA/.fondo"
ditto "$APP" "$ESCENA/$NOMBRE_APP"
cp "$TRABAJO/carga/mac/$INSTRUCCIONES" "$ESCENA/$INSTRUCCIONES"
# TextEdit lo abre como UTF-8 (tildes correctas)
xattr -w com.apple.TextEncoding "UTF-8;134217984" "$ESCENA/$INSTRUCCIONES"
FONDO=""
if [ -f "$TRABAJO/carga/mac/fondo.png" ]; then
  if [ -f "$TRABAJO/carga/mac/fondo@2x.png" ]; then
    tiffutil -cathidpicheck "$TRABAJO/carga/mac/fondo.png" "$TRABAJO/carga/mac/fondo@2x.png" \
      -out "$ESCENA/.fondo/fondo.tiff" && FONDO="fondo.tiff"
  fi
  if [ -z "$FONDO" ]; then
    cp "$TRABAJO/carga/mac/fondo.png" "$ESCENA/.fondo/fondo.png"
    FONDO="fondo.png"
  fi
fi
if [ -f "$TRABAJO/carga/mac/icono_volumen.icns" ]; then
  cp "$TRABAJO/carga/mac/icono_volumen.icns" "$ESCENA/.VolumeIcon.icns"
fi
ls -la "$ESCENA"
fin

grupo "Crear el .dmg"
hdiutil detach "/Volumes/$VOLUMEN" -force >/dev/null 2>&1 || true
MEGAS=$(( $(du -sm "$ESCENA" | cut -f1) + 40 ))
hdiutil create -volname "$VOLUMEN" -srcfolder "$ESCENA" -fs HFS+ -format UDRW \
  -size "${MEGAS}m" -ov "$TRABAJO/rw.dmg"
hdiutil attach -readwrite -noverify -noautoopen -nobrowse -mountpoint "/Volumes/$VOLUMEN" "$TRABAJO/rw.dmg"
if [ -f "/Volumes/$VOLUMEN/.VolumeIcon.icns" ] && command -v SetFile >/dev/null 2>&1; then
  SetFile -a C "/Volumes/$VOLUMEN" && echo "Icono del volumen puesto"
fi

# Ventana del .dmg con Finder. En algunos Mac de CI Finder no responde a AppleScript: si
# falla o tarda, el .dmg queda igual de útil (sin fondo ni posiciones).
cat > "$TRABAJO/ventana.applescript" <<FIN_GUION
tell application "Finder"
  tell disk "$VOLUMEN"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 840, 548}
    set opciones to the icon view options of container window
    set arrangement of opciones to not arranged
    set icon size of opciones to 112
    set text size of opciones to 13
    if "$FONDO" is not "" then set background picture of opciones to file ".fondo:$FONDO"
    set position of item "$NOMBRE_APP" of container window to {150, 185}
    set position of item "$INSTRUCCIONES" of container window to {565, 325}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
FIN_GUION
osascript "$TRABAJO/ventana.applescript" &
PID_FINDER=$!
for _ in $(seq 1 90); do
  kill -0 "$PID_FINDER" 2>/dev/null || break
  sleep 1
done
if kill -0 "$PID_FINDER" 2>/dev/null; then
  kill "$PID_FINDER" 2>/dev/null || true
  echo "::warning::Finder no respondió: el .dmg queda sin fondo ni posiciones de iconos"
elif wait "$PID_FINDER"; then
  echo "Ventana del .dmg preparada (fondo y posiciones)"
  ls -la "/Volumes/$VOLUMEN/.DS_Store" || true
else
  echo "::warning::Finder no pudo preparar la ventana: el .dmg queda sin fondo ni posiciones"
fi
chmod -Rf go-w "/Volumes/$VOLUMEN" || true
sync
for intento in 1 2 3 4 5; do
  if hdiutil detach "/Volumes/$VOLUMEN"; then break; fi
  sleep 3
  [ "$intento" = 5 ] && hdiutil detach "/Volumes/$VOLUMEN" -force
done
rm -f "$SALIDA/$NOMBRE_DMG"
hdiutil convert "$TRABAJO/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$SALIDA/$NOMBRE_DMG"
hdiutil verify "$SALIDA/$NOMBRE_DMG"
( cd "$SALIDA" && shasum -a 256 "$NOMBRE_DMG" > "$NOMBRE_DMG.sha256" )
ls -l "$SALIDA"
cat "$SALIDA/$NOMBRE_DMG.sha256"
fin
echo "Listo: $SALIDA/$NOMBRE_DMG"
