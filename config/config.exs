# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

import Config

config :service_continuity,
  ecto_repos: [
    ServiceContinuity.DeskRepo,
    ServiceContinuity.DeliveryRepo,
    ServiceContinuity.CountsRepo
  ],
  pipeline: config_env() != :test,
  south: config_env() == :test

config :service_continuity, ServiceContinuityWeb.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  render_errors: [formats: [html: ServiceContinuityWeb.ErrorHTML], layout: false],
  pubsub_server: ServiceContinuity.PubSub,
  live_view: [signing_salt: "continuity_view_salt"]

config :logger, level: if(config_env() == :test, do: :error, else: :info)
config :phoenix, :json_library, Jason
