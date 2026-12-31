# Baseline v0: library-only phone → Pi 3 → laptop 3D scan

Static capture, kept for reference only (tag `v0-static`). The walked capture is the baseline (tag `v0-baseline`).

Room photos, frames and renders are not included in this repository.

Captured 2026-12-31 at 23:37 (UTC+7). Every later change is measured against this snapshot, on these same 90 frames.

## What was run
1. **Phone.** IP Webcam on Hải's Samsung, 1280×720 MJPEG at http://<PHONE_IP>:8080/video, over the same Wi-Fi network.
2. **Pi 3 (<pi-host>).** `src/pi_grab.cpp` (C++17, g++ 14.2) runs two threads:
   - A receive thread splits the MJPEG stream on the JPEG start/end markers and keeps only the newest frame.
   - A worker decodes the frame to grayscale with stb_image (OpenCV isn't installed) and box-averages it to 320×240. It computes the Laplacian variance and the mean absolute difference against the last keyframe. It keeps a frame if it's sharp (at least 0.7× the rolling median), has moved (difference at least 4) and at most 3 frames per second are kept. Each kept frame's original JPEG bytes are forwarded to the laptop over TCP.
3. **Laptop.** `laptop_recv` saves the frames into `frames/`. `src/run_all.sh` then:
   - downscales to 960×540;
   - runs COLMAP 4.2.1 (SIMPLE_RADIAL, single camera, sequential matcher with overlap 10, then the mapper);
   - trains gsplat 1.5.3 MCMC for 5k steps (cap 1M, opacity-reg 0.01, scale-reg 0.01, random background, no app-opt, seed 42);
   - holds out every 8th registered image for validation.

## Numbers (results/metrics.csv)
| metric | value |
|---|---|
| val PSNR / SSIM / LPIPS | 22.034 dB / 0.8496 / 0.3721 |
| COLMAP registered | 82 of 90 (2,428 points, 0.628 px reprojection) |
| COLMAP time | features 5.7 s, matching 3.6 s, mapper 9.4 s |
| gsplat | 60.5 s training, 20,702 Gaussians, 0.12 GB peak |
| capture | 90 keyframes in 61.2 s (1.47 per s); phone stream 29.9 fps received, 23.0 fps processed, 424 frames overwritten before processing |
| bytes per keyframe | 41,204 B (mean original JPEG) |
| Pi per-frame p50 / p95 (ms) | receive 9.7 / 28.4, decode 31.0 / 33.1, sharpness 8.0 / 8.5, diff 0.40 / 0.47, select 0.007 / 0.009, forward (keyframes) 0.18 / 0.23 |
| Pi temperature | 41.9 °C start, 49.4 °C peak; throttled 0x50000 (sticky bits from a boot-time undervoltage, before this run); no current-state bits set |
| camera-to-laptop latency | **not measured**. The MJPEG stream carries no capture time, and v0 logs no per-frame laptop receive time. |

## Known limits
- **Decode dominates the Pi.** stb_image takes about 31 ms per frame, which limits processing to about 23 fps and drops about 23% of the stream frames. OpenCV, which uses libjpeg-turbo, needs `sudo apt install libopencv-dev` on the Pi.
- **The map is sparse.** COLMAP found only 2,428 points, so MCMC grows to about 21k Gaussians in 5k steps. Blur shows on fine detail, such as the keyboard legends and the screen.
- **There is a 20.9 s pause at the start** (the longest gap between frames) before Hải began moving. The 1.47 keyframes per second is the average over the whole 61 s.
- The validation views come from the same video lap, every 8th frame, so this is not a held-out trajectory.
- **The Pi supply is the Anker charger with the Ugreen cable**, not the official PSU. It showed an undervoltage dip at boot.
- The gsplat checkout carries an optional `GS_VAL_NAMES` patch in `examples/datasets/colmap.py`. It's inactive unless that environment variable is set, and it wasn't set here.

## Reproduce
From the laptop's WSL: `bash $ROOT/phone-3d-scanner/src/run_all.sh <tag>`. This checks `frames.sha256`, rebuilds everything from `frames/` into `$ROOT/bv0_work/<tag>` and `$ROOT/bv0_results/<tag>`, and logs to `logs/run_all_<tag>.log`. A new capture is `bash src/capture.sh <phone_ip>` (it overwrites `frames/`, so do it on a branch). Checkpoints and PLYs aren't in git; see `results/artifacts.txt`.
