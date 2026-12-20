# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.DeskRepo do
  @moduledoc false
  use Ecto.Repo, otp_app: :service_continuity, adapter: Ecto.Adapters.Postgres
end

defmodule ServiceContinuity.SouthRepo do
  @moduledoc "Second desk for database boundary tests only."
  use Ecto.Repo, otp_app: :service_continuity, adapter: Ecto.Adapters.Postgres
end

defmodule ServiceContinuity.DeliveryRepo do
  @moduledoc false
  use Ecto.Repo, otp_app: :service_continuity, adapter: Ecto.Adapters.Postgres
end

defmodule ServiceContinuity.CountsRepo do
  @moduledoc false
  use Ecto.Repo, otp_app: :service_continuity, adapter: Ecto.Adapters.Postgres
end
