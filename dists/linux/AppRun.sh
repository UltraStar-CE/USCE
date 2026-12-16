#!/bin/sh
# The relay links OpenSSL statically. Its build host's /usr/lib/ssl may
# not exist on the user's system. Keep explicit trust settings intact.
if [ -z "${SSL_CERT_FILE+x}${SSL_CERT_DIR+x}" ] && [ ! -r /usr/lib/ssl/cert.pem ]; then
    for bundle in /etc/ssl/cert.pem /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/certs/ca-certificates.crt; do
        if [ -f "$bundle" ] && [ -r "$bundle" ]; then
            export SSL_CERT_FILE="$bundle"
            break
        fi
    done
fi

exec "${APPDIR:-$(dirname "$0")}/usr/bin/usce" "$@"
