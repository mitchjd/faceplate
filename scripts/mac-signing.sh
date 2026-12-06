#!/bin/sh
# Makes the Mac app's signing certificate usable on a CI runner, and tells later steps to sign with it.
# Every release is signed with the same self-signed certificate, so macOS sees each update as the same app and keeps
# its audio permission. It isn't a paid Developer ID: Gatekeeper still asks on the first launch after a download.
# Needs MAC_SIGNING_P12 (the .p12, base64) and MAC_SIGNING_PASSWORD. `--create` makes a new certificate instead:
# users who update to a build signed by a new one are asked for audio permission once more.
set -eu
NAME="Faceplate Self-Signed"

if [ "${1:-}" = "--create" ]; then
    # Writes faceplate-signing.p12 and its password to faceplate-signing.password. Store both as the repository's
    # secrets, then delete the files.
    work=$(mktemp -d)
    cat > "$work/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    password=$(openssl rand -hex 24)
    openssl req -x509 -newkey rsa:2048 -nodes -keyout "$work/key.pem" -out "$work/cert.pem" -days 7300 -config "$work/cert.cnf" 2>/dev/null
    # macOS's security tool reads only the older p12 encryption.
    openssl pkcs12 -export -legacy -inkey "$work/key.pem" -in "$work/cert.pem" -name "$NAME" \
        -out faceplate-signing.p12 -passout "pass:$password"
    rm -rf "$work"
    printf '%s' "$password" > faceplate-signing.password
    echo "Wrote faceplate-signing.p12 and faceplate-signing.password"
    exit 0
fi

keychain="$RUNNER_TEMP/signing.keychain-db"
printf '%s' "$MAC_SIGNING_P12" | base64 --decode > "$RUNNER_TEMP/signing.p12"
security create-keychain -p ci "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p ci "$keychain"
security import "$RUNNER_TEMP/signing.p12" -k "$keychain" -P "$MAC_SIGNING_PASSWORD" -T /usr/bin/codesign
rm "$RUNNER_TEMP/signing.p12"
security set-key-partition-list -S apple-tool:,apple: -s -k ci "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
# codesign only signs with a trusted certificate. The runner is thrown away after the job.
security find-certificate -c "$NAME" -p "$keychain" > "$RUNNER_TEMP/signing.pem"
sudo security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain "$RUNNER_TEMP/signing.pem"
security find-identity -v -p codesigning "$keychain"
echo "SIGN_IDENTITY=$NAME" >> "$GITHUB_ENV"
