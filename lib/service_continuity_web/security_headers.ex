# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuityWeb.SecurityHeaders do
  @moduledoc "Puts the same strict browser headers on every response."
  @behaviour Plug
  import Plug.Conn

  # Nothing is allowed unless named. No inline script or style: the page loads
  # only its own files. Websocket to the same origin is covered by connect-src 'self'.
  # No Strict-Transport-Security on purpose: it would pin "localhost" to https
  # for every port and break other local projects on this machine.
  @headers [
    {"content-security-policy",
     "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; " <>
       "img-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'"},
    {"x-content-type-options", "nosniff"},
    {"referrer-policy", "no-referrer"},
    {"permissions-policy", "camera=(), microphone=(), geolocation=()"},
    {"cross-origin-opener-policy", "same-origin"},
    {"cross-origin-resource-policy", "same-origin"},
    {"x-frame-options", "DENY"}
  ]

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts), do: merge_resp_headers(conn, @headers)
end
