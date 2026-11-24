#!/bin/sh
# Construit build/Bloqus.app (release), la signe, et avec --install la copie dans ~/Applications.
#   ./scripts/build-app.sh            → construit seulement
#   ./scripts/build-app.sh --install  → construit, installe dans ~/Applications et relance
#
# Signature : utilise le certificat « Bloqus Local Signing » s'il existe
# (voir scripts/create-signing-cert.sh), sinon une signature ad hoc.
# Avec la signature ad hoc, macOS redemande l'autorisation Chrome après chaque build.
set -e
cd "$(dirname "$0")/.."

IDENTITY="Bloqus Local Signing"
APP=build/Bloqus.app

echo "→ Compilation (release)…"
swift build -c release --product Bloqus
BIN="$(swift build -c release --show-bin-path)/Bloqus"

echo "→ Assemblage de $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Bloqus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/" || true
# Traductions (fr = langue source, en = Resources/en.lproj).
for lproj in Resources/*.lproj; do
  cp -R "$lproj" "$APP/Contents/Resources/"
done

if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  echo "→ Signature avec « $IDENTITY »"
  codesign --force --sign "$IDENTITY" "$APP"
else
  echo "→ Signature ad hoc (lancez scripts/create-signing-cert.sh pour une signature stable)"
  codesign --force --sign - "$APP"
fi
codesign --verify "$APP"

if [ "$1" = "--install" ]; then
  # ~/Applications : pas besoin d'être administrateur.
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
  echo "→ Installation dans $DEST"
  if pgrep -x Bloqus >/dev/null; then
    pkill -x Bloqus || true
    sleep 1
  fi
  rm -rf "$DEST/Bloqus.app"
  cp -R "$APP" "$DEST/Bloqus.app"
  open "$DEST/Bloqus.app"
  echo "✓ Bloqus installé et lancé (sablier dans la barre de menus)."
else
  echo "✓ $APP prêt. Lancez-le avec : open $APP"
fi
