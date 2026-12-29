#!/bin/sh
# Makes a certificate for signing Notch Hub on this Mac only, so macOS knows each update as the same app
# and keeps its permissions. Run once. The key stays in the login keychain and cannot be exported.
set -eu
name="Notch Hub Local Signing"
if security find-certificate -c "$name" >/dev/null 2>&1; then echo "\"$name\" is there already"; exit 0; fi
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/settings" <<SETTINGS
[req]
distinguished_name = who
x509_extensions = signing
prompt = no
[who]
CN = $name
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
SETTINGS
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/settings" -keyout "$work/key" -out "$work/certificate" 2>/dev/null
/usr/bin/openssl rand -hex 24 > "$work/password"
/usr/bin/openssl pkcs12 -export -inkey "$work/key" -in "$work/certificate" -name "$name" -passout "file:$work/password" -out "$work/both.p12"
# Only codesign may use the key without asking.
security import "$work/both.p12" -f pkcs12 -x -P "$(cat "$work/password")" -T /usr/bin/codesign >/dev/null
echo "Made \"$name\""
