# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuityWeb.DeskLiveTest do
  use ServiceContinuity.Lab
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  @endpoint ServiceContinuityWeb.Endpoint
  test "two tabs stay consistent, repeat is harmless, remount restores state" do
    {:ok, a, _} = live(build_conn(), "/")
    {:ok, b, _} = live(build_conn(), "/")
    assert render_click(element(a, "#reserve-2")) =~ "Confirmation queued"
    assert has_element?(b, "#cancel-2")
    assert render_click(element(a, "#repeat")) =~ "Repeat recognized"
    assert Delivery.drain() == 1
    {:ok, c, _} = live(build_conn(), "/")
    assert has_element?(c, "#cancel-2")
    render_click(element(b, "#cancel-2"))
    assert has_element?(a, "#reserve-2")
    render_click(element(a, "#service-permits"))
    assert has_element?(a, "#service-permits[aria-pressed=true]")
  end

  test "the periodic refresh shows bookings made elsewhere and a day with no adjacent pair" do
    {:ok, a, _} = live(build_conn(), "/")
    # Every other window, booked outside the page: no two free windows sit side by side.
    for slot <- [0, 2, 4, 6, 8, 10],
        do: assert({:ok, :created} = Scheduling.reserve(key(), "documents", slot))

    send(a.pid, :sync)
    html = render(a)
    assert has_element?(a, "#cancel-10")
    assert html =~ "No adjacent openings"
  end

  test "unissued clicks never book" do
    {:ok, a, _} = live(build_conn(), "/")
    render_click(a, "reserve", %{"slot" => "2", "service" => "documents", "key" => key()})
    assert has_element?(a, "#reserve-2")
    assert [] = Scheduling.active("documents")
  end
end
