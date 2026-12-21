# Nine-minute walkthrough

Use a laptop on loopback with synthetic data. Have two tabs side by side. Run checks on the separate test database. Introduce the exercise as a single-node proof of behavior under named faults. Avoid projecting any government records or credentials.

| Time | Action | What to look for |
|---|---|---|
| 0–1 | Open the North office. Notice the three services, twelve windows and two counts. | One simulated day with no citizen fields. The count role sees all desks in aggregate. |
| 1–2 | Reserve one document pickup in tab A. | Tab B updates. A short ticket appears. Delivery may already have completed when you look. |
| 2–3 | Click Replay in A. Cancel in B. Replay again in A. | No second event on retry and no resurrection after cancellation. A new reservation can reuse the slot. |
| 3–4 | Reload a tab. | The database reconstructs bookings and events. Ephemeral last-request controls disappear. |
| 4–5 | Run `mix test test/permissions_test.exs` in a second terminal. | Real PostgreSQL denials protect underlying rows and privileges even with direct SQL. |
| 5–6 | Run `mix test test/resilience_test.exs --trace`. | The suite kills its own delivery consumer and native child. The running dev server is deliberately unaffected. |
| 6–7 | Run `make restart`. | One VM commits without delivery and halts. A new VM finds exactly one pending event for that scenario. |
| 7–9 | Run `make measure` and open the new JSON. | One winner per wave at three contention levels. Explain timer boundaries and compare expected conflicts with failures. |

## Optional live demo with a paused pipeline

For the server process use `iex -S mix phx.server` instead of make demo after setup. These commands apply only inside that lab VM. Do not expose remote Erlang or add a browser control for fault injection.

```elixir
alias ServiceContinuity.Delivery
:ok = Supervisor.terminate_child(ServiceContinuity.Supervisor, Delivery.Pipeline)
# Reserve a window in the browser and confirm the timeline stays queued.
{:ok, _} = Supervisor.restart_child(ServiceContinuity.Supervisor, Delivery.Pipeline)
# The pending events should clear. Compare until the desk reports Delivered.
```

The manual exercise is a controlled pause. The automated test separately forces a consumer crash. A full in-memory session reset may require reloading the browser after an application restart, because the page process starts again from an empty state.

## Narrated video

`make video` can add a spoken track and bottom subtitles. The order is: first `PIPER_VOICE=<voice.onnx> make narration` (or `python3 scripts/narrate_video.py voices <folder>`) makes one clip per step and a `durations.json`; then `NARRATION_DIR=<folder> VIDEO_DIR=<video_dir> make video` records the browser, keeping each subtitle up for its clip plus a short gap, and writes `timeline.json`; then `FFMPEG=<ffmpeg> python3 scripts/narrate_video.py mux <video_dir> <folder>` places the clips on the timeline and writes `demo.mp4` (H.264 and AAC). The tools are Piper (`piper-tts`) for speech and ffmpeg for the join. The voice is `en_US-ljspeech-high` from `rhasspy/piper-voices`, trained on the LJ Speech dataset, which its model card lists as public domain. The text of every step is the `NARRATION` list in `scripts/demo_video.py`.

## Honest conclusion

State exactly what passed and which control enforced it. Uniqueness came from PostgreSQL. OTP restored a worker. Phoenix refreshed observers. The Rust process could fail independently. The test has no real recipient, proof of real-world execution, credential provider, accredited environment, cluster failover or comparison stack.
