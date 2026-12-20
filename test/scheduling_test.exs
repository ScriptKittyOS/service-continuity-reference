# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.SchedulingTest do
  use ServiceContinuity.Lab

  test "failed inputs never create a reservation" do
    before = Reporting.counts()

    for args <- [
          [key(), "unknown", 1],
          [key(), "documents", 12],
          ["not-an-id", "documents", 0],
          [key(), "documents", "0"]
        ] do
      assert {:error, :invalid} = apply(Scheduling, :reserve, args)
    end

    assert Scheduling.cancel(key()) == {:error, :missing}
    assert Scheduling.cancel(nil) == {:error, :invalid}
    assert Reporting.counts() == before
  end

  test "24 distinct requests race for one window" do
    assert race(24, fn -> Scheduling.reserve(key(), "permits", 7) end) == %{
             {:ok, :created} => 1,
             {:error, :taken} => 23
           }

    assert [%{slot: 7}] = Scheduling.active("permits")
    assert Delivery.drain() == 1
  end

  test "concurrent retries and cancellation have one durable outcome each" do
    id = key()

    assert race(16, fn -> Scheduling.reserve(id, "documents", 0) end) == %{
             {:ok, :created} => 1,
             {:ok, :replayed} => 15
           }

    assert {:error, :key_conflict} = Scheduling.reserve(id, "documents", 1)

    assert race(12, fn -> Scheduling.cancel(id) end) == %{
             {:ok, :cancelled} => 1,
             {:ok, :replayed} => 11
           }

    assert {:ok, :replayed} = Scheduling.reserve(id, "documents", 0)
    assert [] = Scheduling.active("documents")
    assert Delivery.drain() == 2
    assert {:ok, :created} = Scheduling.reserve(key(), "documents", 0)
  end

  test "rollback removes both state and trigger event" do
    id = key()

    assert {:error, :forced} =
             DeskRepo.transact(fn ->
               DeskRepo.query!(
                 "INSERT INTO bookings (ticket,service,slot) VALUES ($1::text::uuid,'permits',3)",
                 [id]
               )

               assert Enum.any?(Scheduling.recent(), &(&1.ticket == id))
               {:error, :forced}
             end)

    assert Scheduling.active("permits") == []
    refute Enum.any?(Scheduling.recent(), &(&1.ticket == id))
    assert Delivery.drain() == 0
  end

  test "DB rejects reactivation even via direct SQL" do
    id = key()
    Scheduling.reserve(id, "permits", 0)
    Scheduling.cancel(id)

    e =
      assert_raise Postgrex.Error, fn ->
        DeskRepo.query!("UPDATE bookings SET cancelled=false WHERE ticket=$1::text::uuid", [id])
      end

    assert e.postgres.code == :check_violation
  end
end
