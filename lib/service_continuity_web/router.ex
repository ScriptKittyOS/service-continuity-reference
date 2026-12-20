# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuityWeb.Router do
  use Phoenix.Router, helpers: false
  import Phoenix.LiveView.Router

  # sobelow_skip ["Config.CSP", "Config.Headers"]
  # The endpoint puts these headers on every answer, assets and errors included
  # (ServiceContinuityWeb.SecurityHeaders). test/secure_defaults_test.exs checks them.
  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ServiceContinuityWeb.Layout, :root}
    plug :protect_from_forgery
  end

  scope "/" do
    pipe_through :browser
    live "/", ServiceContinuityWeb.DeskLive
  end
end

defmodule ServiceContinuityWeb.Layout do
  @moduledoc false
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width,initial-scale=1" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>Appointment desk · Service Continuity Reference</title>
        <link rel="stylesheet" href="/assets/app.css" />
        <script defer src="/assets/phoenix.min.js">
        </script>
        <script defer src="/assets/phoenix_live_view.min.js">
        </script>
        <script defer src="/assets/app.js">
        </script>
      </head>
      <body>{@inner_content}</body>
    </html>
    """
  end
end
