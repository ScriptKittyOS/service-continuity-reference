#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
#
# Installs the two Mix build tools, Hex and rebar3, at fixed versions. Each
# download is checked against a SHA-512 written here, so a changed file on the
# server is refused. The checksums are the ones hex.pm lists for these builds.
set -euo pipefail

otp="$(erl -noshell -eval 'io:put_chars(erlang:system_info(otp_release)), halt().')"
[ "$otp" = 28 ] || { echo "install_build_tools: these pins are for OTP 28, not OTP $otp" >&2; exit 1; }

mix archive.install https://builds.hex.pm/installs/1.20.0/hex-2.8.0-otp-28.ez \
  --sha512 344997029c6ddba0965afb317b0d079e4446a6ab94c9bf21cdbc1d6505c02875ef012fc0bb4e840f3e53c9de7c9ea7ec93408148dbb6dadaba68e7e94e996e3b \
  --force
mix local.rebar rebar3 https://builds.hex.pm/installs/1.18.4/rebar3-3.28.0-otp-28 \
  --sha512 518c2956c6a73a3522fd13b5c2a031c7524ee753c956161d37a38803be568ed1d7d7fae62ab31989d197271f12198ba9f2616fbc94bc042b6775b1be619eeedc \
  --force
