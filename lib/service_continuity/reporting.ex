# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.Reporting do
  @moduledoc "The summary login has no SELECT on the underlying tables."
  def counts do
    [[active, cancelled]] =
      ServiceContinuity.CountsRepo.query!("SELECT active, cancelled FROM capacity_summary").rows

    %{active: active, cancelled: cancelled}
  end
end
