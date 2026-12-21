# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.MixProject do
  use Mix.Project

  def project do
    [
      app: :service_continuity,
      version: "0.1.0",
      elixir: "~> 1.20",
      elixirc_paths: if(Mix.env() == :test, do: ["lib", "test/support"], else: ["lib"]),
      test_coverage: [summary: [threshold: 90]],
      deps: deps(),
      releases: [service_continuity: [steps: [:assemble, &copy_otp_version/1, &drop_cookie/1]]]
    ]
  end

  # RuntimeFloor reads this file, and Mix leaves it out of a release.
  defp copy_otp_version(release) do
    path = Path.join(["releases", System.otp_release(), "OTP_VERSION"])
    target = Path.join(release.path, path)
    File.mkdir_p!(Path.dirname(target))
    File.cp!(Path.join(:code.root_dir(), path), target)
    release
  end

  # The start script makes a fresh cookie each time (rel/env.sh.eex), so the
  # release holds no stored secret and two builds of the same source match.
  defp drop_cookie(release) do
    File.rm!(Path.join([release.path, "releases", "COOKIE"]))
    release
  end

  def application do
    [
      mod: {ServiceContinuity.Application, []},
      extra_applications: [:logger, :runtime_tools, :crypto]
    ]
  end

  defp deps do
    [
      {:phoenix, "~> 1.8.0"},
      {:phoenix_live_view, "~> 1.1"},
      {:phoenix_html, "~> 4.1"},
      {:bandit, "~> 1.6"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, "~> 0.21"},
      {:jason, "~> 1.4"},
      {:gen_stage, "~> 1.3"},
      {:lazy_html, "~> 0.1", only: :test},
      {:stream_data, "~> 1.4", only: :test},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.20", only: [:dev, :test], runtime: false}
    ]
  end
end
