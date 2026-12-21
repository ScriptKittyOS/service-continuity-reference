# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

import Config

# This is still a lab for made-up data. It is safe by default (private
# passwords, encrypted database link, https page on loopback only), but it is
# not a service to put real people's records into.
#
# Secrets live in .lab/ (or SC_LAB_DIR), created by `make setup`. Nothing
# secret is written in source.
lab_dir = System.get_env("SC_LAB_DIR") || Path.join(File.cwd!(), ".lab")

lab_file = fn name ->
  case File.read(Path.join(lab_dir, name)) do
    {:ok, text} when byte_size(text) > 0 ->
      String.trim(text)

    _ ->
      raise "Missing or empty #{name} in #{lab_dir}. Run `make setup` first; it creates this folder."
  end
end

lab_path = fn name ->
  path = Path.join(lab_dir, name)
  lab_file.(name)
  path
end

db = if config_env() == :test, do: "continuity_test", else: "continuity_dev"

# Check the database certificate against our own lab CA, check its name, and
# allow only TLS 1.3. A different CA, or no TLS, makes the connection fail.
db_ssl = [
  cacertfile: lab_path.("ca.pem"),
  verify: :verify_peer,
  versions: [:"tlsv1.3"],
  server_name_indication: ~c"localhost",
  customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
]

for {repo, user, size} <- [
      {ServiceContinuity.DeskRepo, "sc_north", 8},
      {ServiceContinuity.SouthRepo, "sc_south", 2},
      {ServiceContinuity.DeliveryRepo, "sc_delivery", 2},
      {ServiceContinuity.CountsRepo, "sc_counts", 2}
    ] do
  config :service_continuity, repo,
    hostname: "localhost",
    port: String.to_integer(System.get_env("SC_PGPORT", "55488")),
    database: db,
    username: user,
    password: lab_file.("#{user}.pw"),
    ssl: db_ssl,
    socket_options: [:inet],
    pool_size: size,
    log: false,
    timeout: 3000
end

# The test run listens on its own port, so it can run beside a demo.
demo_port = String.to_integer(System.get_env("SC_PORT", "4010"))

port =
  if config_env() == :test,
    do: String.to_integer(System.get_env("SC_TEST_PORT", Integer.to_string(demo_port + 1))),
    else: demo_port

# The address is fixed on purpose: no setting can move the page off loopback.
# There is no http listener at all. No HSTS header is sent: it would make
# browsers insist on https for "localhost" on every port, which would break
# other local projects on the same machine.
config :service_continuity, ServiceContinuityWeb.Endpoint,
  url: [scheme: "https", host: "localhost", port: port],
  http: false,
  https: [
    ip: {127, 0, 0, 1},
    port: port,
    # TLS 1.3 only.
    cipher_suite: :strong,
    certfile: lab_path.("page.crt"),
    keyfile: lab_path.("page.key")
  ],
  # A live connection must come from a page on one of these two host names.
  # Not :conn, which trusts whatever host the browser asked for (DNS rebinding).
  # Written without a port so the list stays literal, which Sobelow can check.
  check_origin: ["//localhost", "//127.0.0.1"],
  secret_key_base: lab_file.("secret_key_base")

# Phoenix only looks at this key when it is absent, so set it only where the
# listener must start by itself (the release and the tests). `mix phx.server`
# turns it on for the demo.
if config_env() in [:prod, :test],
  do: config(:service_continuity, ServiceContinuityWeb.Endpoint, server: true)
