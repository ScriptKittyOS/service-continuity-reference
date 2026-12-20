# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

# Credo runs with its standard checks. Nothing is switched off here. The
# only choice made is which files are read, so scripts and config count too.
%{
  configs: [
    %{
      name: "default",
      files: %{
        included: ["lib/", "test/", "scripts/", "config/", "mix.exs"],
        excluded: [~r"/_build/", ~r"/deps/", ~r"/test/bad_examples/"]
      },
      strict: true,
      color: true
    }
  ]
}
