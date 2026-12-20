# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuityWeb.DeskLiveErrorsTest do
  # What the desk shows when a request is wrong, late, or refused.
  use ServiceContinuity.Lab
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  @endpoint ServiceContinuityWeb.Endpoint

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  # The page only offers valid buttons, so these send the events by hand.
  defp reserve(view, slot) do
    %{key: key, service: service} = assigns(view)
    render_click(view, "reserve", %{"slot" => slot, "key" => key, "service" => service})
  end

  test "a slot that is not a number or is out of range is refused with a plain message" do
    {:ok, view, _} = live(build_conn(), "/")

    for slot <- ["x", "12", "-1", "1.5", "123"] do
      assert reserve(view, slot) =~ "Choose a current window"
    end

    assert Scheduling.active("documents") == []
  end

  test "unknown events and unknown services change nothing" do
    {:ok, view, _} = live(build_conn(), "/")
    assert render_click(view, "service", %{"name" => "passports"}) =~ "Choose a current window"
    assert render_click(view, "no-such-event", %{}) =~ "Choose a current window"
    assert render_click(view, "repeat", %{}) =~ "Choose a current window"
    assert has_element?(view, "#service-documents[aria-pressed=true]")
  end

  test "a window taken by someone else is reported, and a retry is not needed" do
    {:ok, a, _} = live(build_conn(), "/")
    {:ok, b, _} = live(build_conn(), "/")
    assert reserve(a, "5") =~ "Reserved"
    # b still holds its own key, so this is a different request for the same window.
    assert reserve(b, "5") =~ "Someone else just reserved this window"
    assert [%{slot: 5}] = Scheduling.active("documents")
  end

  test "cancelling a ticket that does not exist or is not valid is rejected" do
    {:ok, view, _} = live(build_conn(), "/")
    assert render_click(view, "cancel", %{"ticket" => key()}) =~ "Request rejected"
    assert render_click(view, "cancel", %{"ticket" => "not-a-ticket"}) =~ "Request rejected"
  end
end
