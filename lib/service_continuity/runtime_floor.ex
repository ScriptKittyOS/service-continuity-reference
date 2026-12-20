# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.RuntimeFloor do
  @moduledoc """
  Refuses to start on an Erlang/OTP older than the patched releases for
  CVE-2026-42789. Unknown release lines and unreadable versions are refused too,
  because an unchecked runtime is not a safe one.
  """

  # Lowest patched version per OTP release line.
  @floors %{28 => [28, 5, 0, 8], 29 => [29, 1, 2]}

  @doc "Returns :ok, or {:error, message} when the version is below the floor."
  def check(version) when is_binary(version) do
    case parse(version) do
      {:ok, [line | _] = parts} -> check_line(version, line, parts)
      :error -> {:error, message(inspect(version))}
    end
  end

  def check(other), do: {:error, message(inspect(other))}

  defp check_line(version, line, parts) do
    case Map.fetch(@floors, line) do
      {:ok, floor} ->
        if compare(parts, floor) == :lt,
          do: {:error, message(version)},
          else: :ok

      :error ->
        {:error, message(version)}
    end
  end

  # Numbers only, like "28.5.0.10". Anything else (empty, "-rc1", text) is refused.
  defp parse(version) do
    parts = version |> String.trim() |> String.split(".")

    if parts != [] and Enum.all?(parts, &Regex.match?(~r/\A[0-9]+\z/, &1)),
      do: {:ok, Enum.map(parts, &String.to_integer/1)},
      else: :error
  end

  # Compare number by number so 28.10 is above 28.5; a missing part counts as 0.
  defp compare([], []), do: :eq
  defp compare([], b), do: compare([0], b)
  defp compare(a, []), do: compare(a, [0])
  defp compare([x | _], [y | _]) when x < y, do: :lt
  defp compare([x | _], [y | _]) when x > y, do: :gt
  defp compare([_ | a], [_ | b]), do: compare(a, b)

  defp message(found) do
    allowed =
      Enum.map_join(@floors, " or ", fn {line, floor} ->
        "#{line} from #{Enum.join(floor, ".")}"
      end)

    "Erlang/OTP #{found} is not allowed. Use OTP #{allowed} (CVE-2026-42789). Refusing to start."
  end

  @doc """
  Reads the running OTP version from releases/<major>/OTP_VERSION under the
  Erlang root. A Mix release does not copy that file by itself, so mix.exs adds
  it as a release step. When the file is missing, the check refuses to start.
  """
  # sobelow_skip ["Traversal.FileModule"]
  # The path is built from the Erlang root and release number. No input reaches it.
  def running_version do
    root = :code.root_dir()
    major = :erlang.system_info(:otp_release)

    case File.read(Path.join([to_string(root), "releases", to_string(major), "OTP_VERSION"])) do
      {:ok, text} -> String.trim(text)
      {:error, _} -> ""
    end
  end

  if Mix.env() == :test do
    # Test only: lets a test pretend to run another version. Not compiled elsewhere.
    def current_version do
      case Application.fetch_env(:service_continuity, :otp_version_override) do
        {:ok, version} -> version
        :error -> running_version()
      end
    end
  else
    def current_version, do: running_version()
  end
end
