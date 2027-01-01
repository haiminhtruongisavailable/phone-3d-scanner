# Phone → Pi Latency Workspace (`phone-to-pi` branch)

This branch is the workspace for cutting **phone → Pi latency** in `phone-3d-scanner`.

## Goal

Cut the **~145 ms** delay between phone camera capture and the frame arriving at the Raspberry Pi 3 B+ (currently ~70% of total glass-to-glass latency). At our current control (`960×540`, `q49`, IP Webcam MJPEG), glass-to-glass p50 is **178.7 ms** (p95 **229.2 ms**), missing the `< 150 ms` target because of this hop.

Read the full brief and verified numbers first:
- [Phone→Pi Handoff PDF](../handoff/phone_to_pi_handoff.pdf)
- [2027-01-01 Latency Sweep Results](../results/latency_2027-01-01.md)

## Rules

1. **One change at a time.** Never change resolution, app, codec, and Wi-Fi settings in the same run.
2. **Same-session control.** Always compare each candidate against a fresh control run (`960×540`, `q49`, IP Webcam MJPEG, FPS limit `No limit`) in the same session, same position, same Wi-Fi.
3. **Report `p50`, `p95`, and `n`.** Log both `phone → Pi` and `Pi decode` stages so we know where the time moved.
4. **Noise bar:** A win must beat the same-session control by more than **~7 ms** at p50 (with consistent p95 improvement and no regression in keyframe quality).
5. **Stay in scope:** Do not modify the Pi NEON/sharpness math, COLMAP, or `gsplat` training.
6. **No secrets or room photos in git:** Never commit IP addresses, hostnames, usernames, passwords, or captured room images. Use placeholders like `<PHONE_IP>` and `<PI_IP>`.

## Where to Put Your Work

- **New phone/streaming code** (e.g., CameraX app, RTSP/MJPEG receiver tests): put under `src/phone_to_pi/` (keep existing `src/pi_grab.cpp` behavior intact unless behind an opt-in flag).
- **Result tables & reproduction commands:** add Markdown logs under `docs/phone_to_pi/` (e.g., `docs/phone_to_pi/results.md`) with exact commands and app settings.

## Submitting

When a candidate beats the same-session control beyond the ~7 ms noise floor with keyframe quality unchanged, **open a PR to `main`** with your results table and reproduction commands.
