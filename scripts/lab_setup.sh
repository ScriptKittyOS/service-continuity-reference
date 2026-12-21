#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
#
# Creates the lab's secrets in .lab/ (or $SC_LAB_DIR): random passwords, a
# session secret, and a small throwaway certificate authority that signs one
# certificate for the database and one for the page. Made-up data only.
#
# Run again any time. Complete, valid files are kept. A folder that is only
# partly there is refused, so nothing is guessed or silently replaced.
set -euo pipefail
umask 077

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
lab="${SC_LAB_DIR:-$here/.lab}"

secrets=(postgres.pw sc_north.pw sc_south.pw sc_delivery.pw sc_counts.pw secret_key_base)
certs=(ca.pem db.crt db.key page.crt page.key)
all=("${secrets[@]}" "${certs[@]}")
# Seven days of slack, so a lab that is about to expire is renewed now.
min_left=$((7 * 24 * 3600))

say() { printf 'lab_setup: %s\n' "$*"; }
die() { printf 'lab_setup: %s\n' "$*" >&2; exit 1; }

mkdir -p "$lab"
chmod 700 "$lab"

present=() missing=()
for f in "${all[@]}"; do
  if [ -s "$lab/$f" ]; then present+=("$f"); else missing+=("$f"); fi
done

# Anything else in the folder is not ours; do not build on top of it.
for f in "$lab"/* "$lab"/.[!.]*; do
  [ -e "$f" ] || continue
  name="$(basename "$f")"
  case "$name" in
    .build.*) die "a previous setup was interrupted: '$f' may still hold the CA private key. Delete it (rm -rf '$f'), then run setup again." ;;
  esac
  case " ${all[*]} " in *" $name "*) ;; *) die "unexpected item '$name' in $lab. Move it away or pick another SC_LAB_DIR." ;; esac
done

if [ "${#present[@]}" -gt 0 ] && [ "${#missing[@]}" -gt 0 ]; then
  die "$lab is half written (missing or empty: ${missing[*]}). I will not guess. Move the folder away and run again to start fresh."
fi

# Certificate set: checks that it chains, matches its keys and is not near expiry.
certs_ok() {
  local c k
  for c in ca.pem db.crt page.crt; do
    openssl x509 -in "$lab/$c" -noout -checkend "$min_left" >/dev/null 2>&1 || return 1
  done
  for c in db page; do
    openssl verify -CAfile "$lab/ca.pem" -purpose sslserver "$lab/$c.crt" >/dev/null 2>&1 || return 1
    [ "$(openssl x509 -in "$lab/$c.crt" -noout -pubkey)" = "$(openssl pkey -in "$lab/$c.key" -pubout 2>/dev/null)" ] || return 1
    k="$(openssl x509 -in "$lab/$c.crt" -noout -ext subjectAltName 2>/dev/null)"
    case "$k" in *"IP Address:127.0.0.1"*"DNS:localhost"* | *"DNS:localhost"*"IP Address:127.0.0.1"*) ;; *) return 1 ;; esac
  done
}

new_secret() { openssl rand -hex "$2" >"$lab/$1"; chmod 600 "$lab/$1"; }

work=""
# Runs on every way out, an error included, so the CA key never stays behind.
cleanup() { if [ -n "$work" ]; then rm -rf "$work"; fi; }
trap cleanup EXIT

make_certs() {
  work="$(mktemp -d "$lab/.build.XXXXXX")"
  # The CA key only ever exists inside this folder and is deleted after signing.
  openssl ecparam -name prime256v1 -genkey -noout -out "$work/ca.key"
  openssl req -x509 -new -key "$work/ca.key" -sha256 -days 365 \
    -subj "/CN=Service Continuity lab CA" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "subjectKeyIdentifier=hash" -out "$work/ca.pem"
  local name
  for name in db page; do
    openssl ecparam -name prime256v1 -genkey -noout -out "$work/$name.key"
    openssl req -new -key "$work/$name.key" -subj "/CN=localhost" -out "$work/$name.csr"
    printf '%s\n' \
      "basicConstraints=critical,CA:FALSE" \
      "keyUsage=critical,digitalSignature" \
      "extendedKeyUsage=serverAuth" \
      "subjectAltName=IP:127.0.0.1,DNS:localhost" \
      "subjectKeyIdentifier=hash" \
      "authorityKeyIdentifier=keyid" >"$work/leaf.ext"
    # A random serial number, given directly: -CAcreateserial writes a file whose
    # path OpenSSL cuts at about 256 characters, which breaks deep checkouts.
    local log
    log="$(openssl x509 -req -in "$work/$name.csr" -CA "$work/ca.pem" -CAkey "$work/ca.key" \
      -set_serial "0x$(openssl rand -hex 16)" -sha256 -days 365 \
      -extfile "$work/leaf.ext" -out "$work/$name.crt" 2>&1)" || die "signing the $name certificate failed: $log"
  done
  rm -f "$work/ca.key"
  for f in "${certs[@]}"; do
    chmod 600 "$work/$f"
    mv -f "$work/$f" "$lab/$f"
  done
  cleanup
  work=""
}

if [ "${#present[@]}" -eq 0 ]; then
  for f in postgres.pw sc_north.pw sc_south.pw sc_delivery.pw sc_counts.pw; do new_secret "$f" 32; done
  new_secret secret_key_base 64
  make_certs
  say "created new secrets and certificates in $lab"
elif certs_ok; then
  say "everything in $lab is complete and valid for at least 7 more days; kept as is"
else
  say "certificates in $lab are expired, close to expiry or do not match; renewing them (passwords kept)"
  make_certs
  certs_ok || die "new certificates still fail the checks"
fi

# Last word: modes must be exactly what we promise.
chmod 700 "$lab"
for f in "${all[@]}"; do chmod 600 "$lab/$f"; done
[ ! -e "$lab/ca.key" ] || die "CA key is still present"
say "done. Files in $lab are private to you (mode 0600)."
