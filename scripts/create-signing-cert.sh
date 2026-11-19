#!/bin/sh
# Crée un certificat de signature local « Bloqus Local Signing » dans le trousseau de session.
# À lancer une seule fois. macOS demandera votre mot de passe pour lui faire confiance.
#
# Pourquoi : macOS mémorise l'autorisation « Bloqus peut contrôler Chrome » par signature.
# Avec une signature ad hoc, elle change à chaque build et l'autorisation est redemandée.
# Avec ce certificat, la signature reste stable d'un build à l'autre.
set -e

NAME="Bloqus Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "Le certificat « $NAME » existe déjà."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cfg" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cfg" 2>/dev/null

# Mot de passe aléatoire : le .p12 n'existe que le temps de l'import, dans un dossier temporaire privé.
P12_PASS="$(openssl rand -hex 16)"

# -legacy si OpenSSL 3 (sinon le trousseau macOS refuse le .p12) ; LibreSSL n'en a pas besoin.
LEGACY=""
openssl version | grep -q "^OpenSSL 3" && LEGACY="-legacy"
openssl pkcs12 -export $LEGACY -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/identity.p12" -name "$NAME" -passout "pass:$P12_PASS"

security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign
echo "→ macOS va demander votre mot de passe pour faire confiance au certificat (signature de code uniquement)."
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"

echo "✓ Certificat « $NAME » créé. Relancez ./scripts/build-app.sh --install"
