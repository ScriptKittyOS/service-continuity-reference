# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuityWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :service_continuity

  @session [
    store: :cookie,
    key: "_service_continuity",
    signing_salt: "continuity_local",
    same_site: "Strict",
    secure: true,
    http_only: true
  ]
  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session]],
    longpoll: false

  # First, so the headers are on every answer: pages, assets and errors alike.
  plug ServiceContinuityWeb.SecurityHeaders

  plug Plug.Static, at: "/assets", from: :service_continuity, only: ~w(app.css app.js)
  plug Plug.Static, at: "/assets", from: :phoenix, only: ~w(phoenix.min.js)
  plug Plug.Static, at: "/assets", from: :phoenix_live_view, only: ~w(phoenix_live_view.min.js)
  plug Plug.RequestId
  plug Plug.Parsers, parsers: [:urlencoded], length: 16_384
  plug Plug.Session, @session
  plug ServiceContinuityWeb.Router
end

defmodule ServiceContinuityWeb.ErrorHTML do
  @moduledoc false
  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end
