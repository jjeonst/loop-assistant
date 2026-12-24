#!/bin/bash
# Optional. Creates a self-signed certificate that is only used to sign Loop on this Mac.
# Without it macOS treats every new build as a different app and asks for permissions again.
# Remove it in Keychain Access by deleting "Loop Local Signing".
set -euo pipefail
NAME="Loop Local Signing"
KEYCHAIN="${1:-$HOME/Library/Keychains/login.keychain-db}"
if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "The certificate already exists."
    exit 0
fi
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$NAME" \
    -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
SECRET=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -out "$WORK/id.p12" -passout "pass:$SECRET"
security import "$WORK/id.p12" -k "$KEYCHAIN" -P "$SECRET" -T /usr/bin/codesign >/dev/null
echo "Created. The next build will use it."
