#!/bin/sh
# Vérifie que chaque texte de l'interface a sa traduction anglaise.
# Le compilateur Swift extrait les textes traduisibles (Text("…"), String(localized:)…),
# puis on les compare à Resources/en.lproj/Localizable.strings.
#   ./scripts/check-strings.sh          → liste les traductions manquantes ou inutilisées
#   ./scripts/check-strings.sh --keys   → affiche toutes les clés extraites
set -e
cd "$(dirname "$0")/.."

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

swift build -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$OUT" >/dev/null

python3 - "$OUT" "$1" <<'PY'
import glob, json, subprocess, sys

out, mode = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else ""
keys = {}
for path in glob.glob(f"{out}/*.stringsdata"):
    data = json.load(open(path))
    for entry in data.get("tables", {}).get("Localizable", []):
        loc = entry.get("location", {})
        keys.setdefault(entry["key"], f'{data["source"].split("/Sources/")[-1]}:{loc.get("startingLine", "?")}')

if mode == "--keys":
    for key in sorted(keys):
        print(key)
    sys.exit(0)

raw = subprocess.run(["plutil", "-convert", "json", "-o", "-", "Resources/en.lproj/Localizable.strings"],
                     check=True, capture_output=True).stdout
english = json.loads(raw)

missing = sorted(set(keys) - set(english))
unused = sorted(set(english) - set(keys))
for key in missing:
    print(f"manquante  {keys[key]}  {key!r}")
for key in unused:
    print(f"inutilisée  {key!r}")
print(f"{len(keys)} textes, {len(missing)} traduction(s) manquante(s), {len(unused)} inutilisée(s).")
sys.exit(1 if missing else 0)
PY
