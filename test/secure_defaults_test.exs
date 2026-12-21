# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.SecureDefaultsTest do
  @moduledoc """
  Talks to the real database and the real https listener. Each "refused" test
  has a matching control that succeeds with the right settings, so a pass
  cannot come from something else being broken.
  """
  use ExUnit.Case, async: false

  alias ServiceContinuity.{CountsRepo, DeliveryRepo, DeskRepo, SouthRepo}

  @lab_dir System.get_env("SC_LAB_DIR") || Path.join(File.cwd!(), ".lab")
  @setup_script Path.expand("../scripts/lab_setup.sh", __DIR__)

  # Asks for the live connection the way a page on `origin` would, with `host`
  # as the address the browser believes it is talking to.
  defp live_status(origin, host \\ nil) do
    host = host || "localhost:#{port()}"

    opts = [
      :binary,
      active: false,
      verify: :verify_peer,
      cacertfile: lab("ca.pem"),
      server_name_indication: ~c"localhost"
    ]

    {:ok, socket} = :ssl.connect(~c"127.0.0.1", port(), opts, 3000)

    :ok =
      :ssl.send(socket, [
        "GET /live/websocket?vsn=2.0.0 HTTP/1.1\r\nhost: #{host}\r\n",
        "origin: #{origin}\r\nconnection: upgrade\r\nupgrade: websocket\r\n",
        "sec-websocket-version: 13\r\nsec-websocket-key: #{Base.encode64(:crypto.strong_rand_bytes(16))}\r\n\r\n"
      ])

    {:ok, "HTTP/1.1 " <> <<status::binary-size(3)>> <> _} = :ssl.recv(socket, 0, 3000)
    :ssl.close(socket)
    String.to_integer(status)
  end

  # The port comes from the endpoint's own settings, not from the environment.
  defp port,
    do: Application.fetch_env!(:service_continuity, ServiceContinuityWeb.Endpoint)[:https][:port]

  defp lab(name), do: Path.join(@lab_dir, name)
  defp secret(name), do: @lab_dir |> Path.join(name) |> File.read!() |> String.trim()

  # --- database helpers -------------------------------------------------------

  # Connects once, the way the app does (same settings), changing only what we
  # say. No pool and no retries, so a refusal comes back with its own message.
  # Returns :ok or {:error, message}.
  defp try_db(overrides) do
    opts =
      Application.fetch_env!(:service_continuity, DeskRepo)
      |> Keyword.take([:hostname, :port, :database, :username, :password, :ssl, :socket_options])
      |> Keyword.merge(overrides)
      |> Keyword.merge(types: Postgrex.DefaultTypes, timeout: 5000)

    # connect/1 traps exits in the calling process, so it runs in its own task.
    Task.async(fn ->
      case Postgrex.Protocol.connect(opts) do
        {:ok, state} ->
          Postgrex.Protocol.disconnect(%RuntimeError{message: "done"}, state)
          :ok

        {:error, error} ->
          {:error, Exception.message(error)}
      end
    end)
    |> Task.await(10_000)
  end

  defp app_ssl, do: Application.fetch_env!(:service_continuity, DeskRepo)[:ssl]

  describe "database link" do
    test "control: the right password, over verified TLS, connects" do
      assert :ok = try_db([])
    end

    test "no TLS is refused even with the right password, and the reason is the missing encryption" do
      assert {:error, msg} = try_db(ssl: false)
      assert msg =~ "rejects connection"
      assert msg =~ "no encryption"
    end

    test "a wrong password over TLS is refused for the password, not by the access rules" do
      assert {:error, msg} = try_db(password: Base.encode16(:crypto.strong_rand_bytes(12)))
      assert msg =~ "password authentication failed"
    end

    test "a database certificate from a different CA is refused" do
      File.mkdir_p!("tmp/other_ca")
      key = "tmp/other_ca/key.pem"
      crt = "tmp/other_ca/ca.pem"

      {_, 0} =
        System.cmd(
          "openssl",
          ~w(req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1
             -subj /CN=other-ca -keyout #{key} -out #{crt}),
          stderr_to_stdout: true
        )

      ssl = Keyword.put(app_ssl(), :cacertfile, Path.expand(crt))
      assert {:error, msg} = try_db(ssl: ssl)
      # The failure must be the TLS check itself, not the access rules or the password.
      assert msg =~ ~r/unknown ca/i, msg
      refute msg =~ ~r/pg_hba|password/i
    end

    test "a certificate for another host name is refused" do
      ssl = Keyword.put(app_ssl(), :server_name_indication, ~c"other.example")
      assert {:error, msg} = try_db(ssl: ssl)
      # GUESS until the first run prints the real text: OTP reports a failed name
      # check as a bad-certificate or handshake-failure alert.
      assert msg =~ ~r/bad certificate|hostname|handshake failure/i, msg
      refute msg =~ ~r/pg_hba|password|unknown ca/i
    end

    test "TLS 1.2 is refused by the server" do
      ssl = Keyword.put(app_ssl(), :versions, [:"tlsv1.2"])
      assert {:error, msg} = try_db(ssl: ssl)
      # GUESS until the first run prints the real text: the server's alert is "protocol version".
      assert msg =~ ~r/protocol version/i, msg
      refute msg =~ ~r/pg_hba|password/i
    end

    test "the postgres role is rejected over the network, even with its right password" do
      assert {:error, msg} =
               try_db(username: "postgres", password: secret("postgres.pw"), database: "postgres")

      assert msg =~ "rejects connection"
      assert msg =~ ~s(user "postgres")
    end

    test "an app role cannot connect to the postgres database" do
      assert {:error, msg} = try_db(database: "postgres")
      assert msg =~ "rejects connection"
      assert msg =~ ~s(database "postgres")
    end

    test "every pooled connection of every repo is TLS 1.3" do
      sql = "SELECT ssl, version FROM pg_stat_ssl WHERE pid = pg_backend_pid()"

      for repo <- [DeskRepo, SouthRepo, DeliveryRepo, CountsRepo] do
        # Hold several connections at once so the whole pool is looked at.
        rows =
          1..4
          |> Task.async_stream(
            fn _ -> repo.query!("SELECT pg_sleep(0.1)") && repo.query!(sql).rows end,
            max_concurrency: 4
          )
          |> Enum.flat_map(fn {:ok, r} -> r end)

        assert rows != []
        assert Enum.all?(rows, &(&1 == [true, "TLSv1.3"])), "#{inspect(repo)}: #{inspect(rows)}"
      end
    end
  end

  # --- https helpers ----------------------------------------------------------

  defp https_get(path) do
    ssl = [
      verify: :verify_peer,
      cacertfile: String.to_charlist(lab("ca.pem")),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]

    {:ok, {{_, status, _}, headers, body}} =
      :httpc.request(:get, {~c"https://localhost:#{port()}#{path}", []}, [ssl: ssl], [])

    headers = for {k, v} <- headers, do: {List.to_string(k), List.to_string(v)}
    {status, headers, List.to_string(body)}
  end

  @expected_headers [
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

  describe "page" do
    test "control: the page is served over https, checked against the lab CA" do
      {status, _headers, body} = https_get("/")
      assert status == 200
      assert body =~ "Appointment desk"
    end

    test "https with a CA that is not ours is refused" do
      File.mkdir_p!("tmp/other_ca2")
      crt = "tmp/other_ca2/ca.pem"

      {_, 0} =
        System.cmd(
          "openssl",
          ~w(req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1
             -subj /CN=other-ca -keyout tmp/other_ca2/key.pem -out #{crt}),
          stderr_to_stdout: true
        )

      # A fresh TLS connection, so no connection trusted earlier can be reused.
      assert {:error, {:tls_alert, {:unknown_ca, _}}} =
               :ssl.connect(
                 ~c"127.0.0.1",
                 port(),
                 [
                   verify: :verify_peer,
                   cacertfile: Path.expand(crt),
                   server_name_indication: ~c"localhost"
                 ],
                 3000
               )
    end

    test "plain http to the page port gives no page" do
      {:ok, sock} = :gen_tcp.connect(~c"127.0.0.1", port(), [:binary, active: false], 2000)
      :ok = :gen_tcp.send(sock, "GET / HTTP/1.1\r\nhost: localhost\r\nconnection: close\r\n\r\n")
      reply = :gen_tcp.recv(sock, 0, 3000)
      :gen_tcp.close(sock)

      case reply do
        {:error, _} -> :ok
        {:ok, data} -> refute data =~ ~r/^HTTP\/|<html/i
      end
    end

    test "the listener is on loopback only" do
      {out, 0} = System.cmd("ss", ["-H", "-ltn", "sport = :#{port()}"])
      lines = out |> String.split("\n", trim: true)
      assert lines != []
      assert Enum.all?(lines, &(&1 =~ "127.0.0.1:#{port()}"))
    end

    for {name, path, status} <- [
          {"page", "/", 200},
          {"asset", "/assets/app.css", 200},
          {"missing page", "/no-such-page", 404}
        ] do
      test "exact security headers on #{name}" do
        {status, headers, _} = https_get(unquote(path))
        assert status == unquote(status)

        for {name, value} <- @expected_headers do
          assert [^value] = for({^name, v} <- headers, do: v),
                 "header #{name} on #{unquote(path)}"
        end

        refute Enum.any?(headers, fn {k, _} -> k == "strict-transport-security" end)

        refute Enum.any?(headers, fn {k, v} ->
                 k == "content-security-policy" and v =~ "unsafe"
               end)
      end
    end

    test "a live connection from another site is refused" do
      assert live_status("https://localhost:#{port()}") == 101
      assert live_status("https://127.0.0.1:#{port()}", "127.0.0.1:#{port()}") == 101
      assert live_status("https://other.example") == 403
    end

    # Regression (security review, F1): with check_origin: :conn, a page whose
    # name points at 127.0.0.1 (DNS rebinding) matched its own Host header.
    test "a live connection from a rebound name is refused" do
      evil = "evil.example:#{port()}"
      assert live_status("https://#{evil}", evil) == 403
    end

    test "session cookie is Secure, HttpOnly and SameSite=Strict" do
      {200, headers, _} = https_get("/")
      [cookie] = for {"set-cookie", v} <- headers, do: v
      assert cookie =~ "_service_continuity="
      assert cookie =~ ~r/;\s*secure/i
      assert cookie =~ ~r/;\s*HttpOnly/i
      assert cookie =~ ~r/;\s*SameSite=Strict/i
    end
  end

  # --- lab_setup.sh -----------------------------------------------------------

  describe "scripts/lab_setup.sh" do
    @describetag :tmp_dir

    defp run_setup(dir, script \\ @setup_script) do
      System.cmd(script, [], env: [{"SC_LAB_DIR", dir}], stderr_to_stdout: true)
    end

    defp snapshot(dir),
      do:
        for(f <- File.ls!(dir) |> Enum.sort(), into: %{}, do: {f, File.read!(Path.join(dir, f))})

    test "second run keeps every file, modes are private, no CA key left, no secret printed", %{
      tmp_dir: tmp
    } do
      dir = Path.join(tmp, "lab")
      {out1, 0} = run_setup(dir)
      first = snapshot(dir)
      {out2, 0} = run_setup(dir)
      assert snapshot(dir) == first
      assert out2 =~ "kept as is"

      assert File.stat!(dir).mode |> Bitwise.band(0o777) == 0o700

      for f <- Map.keys(first) do
        assert File.stat!(Path.join(dir, f)).mode |> Bitwise.band(0o777) == 0o600, f
      end

      refute Map.has_key?(first, "ca.key")
      assert map_size(first) == 11

      # No generated secret appears in anything the script printed.
      for {name, text} <- first, String.ends_with?(name, ".pw") or name == "secret_key_base" do
        refute out1 =~ String.trim(text)
        refute out2 =~ String.trim(text)
      end

      # Passwords: 32 random bytes as hex, all different.
      pws = for {n, t} <- first, String.ends_with?(n, ".pw"), do: String.trim(t)
      assert Enum.all?(pws, &(&1 =~ ~r/\A[0-9a-f]{64}\z/))
      assert length(Enum.uniq(pws)) == length(pws)

      # Page and database certificates chain to the CA and carry both names.
      for c <- ~w(db page) do
        {_, 0} =
          System.cmd("openssl", [
            "verify",
            "-CAfile",
            Path.join(dir, "ca.pem"),
            "-purpose",
            "sslserver",
            Path.join(dir, c <> ".crt")
          ])

        {san, 0} =
          System.cmd("openssl", [
            "x509",
            "-in",
            Path.join(dir, c <> ".crt"),
            "-noout",
            "-ext",
            "subjectAltName"
          ])

        assert san =~ "IP Address:127.0.0.1"
        assert san =~ "DNS:localhost"
      end
    end

    # Regression: OpenSSL's -CAcreateserial failed with "File name too long"
    # once the folder path passed about 255 characters, and the error was hidden.
    test "works in a folder whose path is longer than 255 characters", %{tmp_dir: tmp} do
      dir = Path.join([tmp | List.duplicate(String.duplicate("d", 60), 5)] ++ ["lab"])
      assert byte_size(dir) > 255

      {out, status} = run_setup(dir)
      assert status == 0, out
      assert File.exists?(Path.join(dir, "ca.pem"))
      refute File.exists?(Path.join(dir, "ca.key"))
    end

    # Security review, F3: a hard kill can leave the signing folder, with the CA key.
    test "a folder left by an interrupted run is refused, and the message says what to delete",
         %{tmp_dir: tmp} do
      dir = Path.join(tmp, "lab")
      File.mkdir_p!(Path.join(dir, ".build.abc123"))
      {out, status} = run_setup(dir)
      assert status != 0
      # Not "interrupted": ExUnit puts the test's name, and so that word, in the path.
      assert out =~ "may still hold the CA private key"
      assert out =~ ".build.abc123"
      assert File.dir?(Path.join(dir, ".build.abc123"))
    end

    test "a half-written folder is refused and left untouched", %{tmp_dir: tmp} do
      dir = Path.join(tmp, "lab")
      {_, 0} = run_setup(dir)
      File.rm!(Path.join(dir, "db.key"))
      before = snapshot(dir)
      {out, status} = run_setup(dir)
      assert status != 0
      assert out =~ "half written"
      assert snapshot(dir) == before
    end

    test "certificates that are too close to expiry are renewed and passwords are kept", %{
      tmp_dir: tmp
    } do
      dir = Path.join(tmp, "lab")
      {_, 0} = run_setup(dir)
      before = snapshot(dir)

      # Same script, but asking for 400 days of validity left (certificates last 365).
      strict = Path.join(tmp, "strict_setup.sh")

      File.write!(
        strict,
        File.read!(@setup_script) |> String.replace("$((7 * 24 * 3600))", "$((400 * 24 * 3600))")
      )

      File.chmod!(strict, 0o700)
      {out, status} = System.cmd(strict, [], env: [{"SC_LAB_DIR", dir}], stderr_to_stdout: true)
      # The renewed certificates are again only 365 days long, so the final check fails
      # loudly. That is the point: it proves the renewal branch ran and the check can fail.
      assert status != 0
      assert out =~ "renewing them"
      after_run = snapshot(dir)
      assert after_run["ca.pem"] != before["ca.pem"]
      for f <- ~w(postgres.pw sc_north.pw secret_key_base), do: assert(after_run[f] == before[f])
    end
  end
end
