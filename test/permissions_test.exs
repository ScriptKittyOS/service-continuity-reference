# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.PermissionsTest do
  use ServiceContinuity.Lab

  test "no application login is owner, superuser or RLS-exempt" do
    for repo <- [DeskRepo, SouthRepo, CountsRepo, DeliveryRepo] do
      assert [[false, false, false]] =
               repo.query!("""
               SELECT rolsuper,rolbypassrls,pg_has_role(current_user,relowner,'MEMBER')
               FROM pg_roles,pg_class WHERE rolname=current_user AND relname='bookings'
               """).rows
    end
  end

  test "two logins, independent occupancy, no unfiltered ticket or inbox leak" do
    id = key()
    assert {:ok, :created} = Scheduling.reserve(id, "benefits", 8)
    assert Delivery.drain() == 1

    for table <- ~w(bookings events) do
      assert [] =
               SouthRepo.query!("SELECT * FROM #{table} WHERE ticket=$1::text::uuid", [id]).rows
    end

    [%{id: event_id} | _] = Scheduling.recent()
    assert [] = SouthRepo.query!("SELECT * FROM inbox WHERE event_id=$1", [event_id]).rows

    assert %{num_rows: 0} =
             SouthRepo.query!("UPDATE bookings SET cancelled=true WHERE ticket=$1::text::uuid", [
               id
             ])

    assert %{num_rows: 1} =
             SouthRepo.query!(
               "INSERT INTO bookings(ticket,service,slot) VALUES ($1::text::uuid,'benefits',8)",
               [key()]
             )

    assert Reporting.counts().active == 2
    assert [%{ticket: ^id}] = Scheduling.active("benefits")
  end

  test "counts reader cannot read records or mutate bookings" do
    assert is_integer(Reporting.counts().cancelled)

    for table <- ~w(events bookings inbox) do
      denied(fn -> CountsRepo.query!("SELECT * FROM #{table}") end)
    end

    denied(fn -> CountsRepo.query!("UPDATE bookings SET cancelled=true WHERE false") end)
    denied(fn -> CountsRepo.query!("SET ROLE sc_north") end)
  end

  test "delivery sees identifiers only, desk cannot forge event or delivery" do
    for sql <- [
          "SELECT * FROM bookings",
          "SELECT ticket FROM events",
          "DELETE FROM inbox WHERE false"
        ] do
      denied(fn -> DeliveryRepo.query!(sql) end)
    end

    for sql <- [
          "DELETE FROM bookings WHERE false",
          "UPDATE bookings SET desk='sc_south' WHERE false",
          "INSERT INTO events DEFAULT VALUES",
          "INSERT INTO inbox DEFAULT VALUES",
          "SET ROLE sc_south"
        ] do
      denied(fn -> DeskRepo.query!(sql) end)
    end
  end
end
