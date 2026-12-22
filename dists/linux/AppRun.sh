#!/bin/sh
# The statically linked relay uses the build host's OpenSSL defaults.
# Respect explicit trust settings, including an intentionally empty value.
if [ -z "${SSL_CERT_FILE+x}${SSL_CERT_DIR+x}" ]; then
    for bundle in /usr/lib/ssl/cert.pem /etc/ssl/cert.pem \
        /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt \
        /etc/ssl/ca-bundle.pem /etc/pki/tls/cacert.pem \
        /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem; do
        if [ -f "$bundle" ] && [ -r "$bundle" ] && [ -s "$bundle" ]; then
            export SSL_CERT_FILE="$bundle"
            break
        fi
    done

    # OpenSSL looks up CA certificates by subject hash in a CA directory.
    if [ -z "$SSL_CERT_FILE" ]; then
        for cert in /usr/lib/ssl/certs/????????.0 /etc/ssl/certs/????????.0 /etc/pki/tls/certs/????????.0; do
            if [ -f "$cert" ] && [ -r "$cert" ] && [ -s "$cert" ]; then
                export SSL_CERT_DIR="${cert%/*}"
                break
            fi
        done
        if [ -z "$SSL_CERT_DIR" ]; then
            export USCE_APPIMAGE_NO_CA=1
        fi
    fi
fi

exec "${APPDIR:-$(dirname "$0")}/usr/bin/usce" "$@"
