# Baseline v0: library-only phone → Pi 3 → laptop 3D scan (walked capture)

Captured 2026-12-31 at 23:45:57 (UTC+7), while Hải walked slowly round the room. Every later change is measured against this snapshot, on these same 90 frames. The frames, room photos and renders are kept privately and are not in this repository; `results/artifacts.txt` lists the checkpoint and PLY by sha256 and size.

This replaces the first freeze, a capture where Hải barely moved. That static capture is kept for reference only (tag `v0-static` in this repository; original private commit ba96209). This walked capture is baseline v0 (tag `v0-baseline`; original private commit 4945e94, measurement protocol from 6c65616).

## What was run
1. **Phone.** IP Webcam on Hải's Samsung, 1280×720 MJPEG at http://<PHONE_IP>:8080/video, over the same Wi-Fi network.
2. **Pi 3 (<pi-host>).** `src/pi_grab.cpp` (C++17, g++ 14.2) runs two threads:
   - A receive thread splits the MJPEG stream on the JPEG start/end markers and keeps only the newest frame.
   - A worker decodes the frame to grayscale with stb_image (OpenCV isn't installed) and box-averages it to 320×240. It computes the Laplacian variance and the mean absolute difference against the last keyframe. It keeps a frame if it's sharp (at least 0.7× the rolling median), has moved (difference at least 4) and at most 3 frames per second are kept. Each kept frame's original JPEG bytes are forwarded to the laptop over TCP.
3. **Laptop.** `laptop_recv` saves the frames into `frames/`. `src/run_all.sh` then:
   - downscales to 960×540 (LANCZOS, JPEG q95);
   - by default, copies the frozen COLMAP model `colmap/sparse0/` (walk1's sparse/0) to `sparse/0` and skips feature extraction, matching and mapping; with `--full` it runs COLMAP 4.2.1 from scratch (SIMPLE_RADIAL, single camera, sequential matcher with overlap 10, then the mapper);
   - trains gsplat 1.5.3 MCMC for 5k steps (cap 1M, opacity-reg 0.01, scale-reg 0.01, random background, no app-opt, seed 42);
   - holds out every 8th registered image for validation.

## Numbers (results/metrics.csv, run walk1)
| metric | value |
|---|---|
| val PSNR / SSIM / LPIPS | 27.515 dB / 0.8902 / 0.1699 |
| COLMAP registered | 90 of 90 (6,457 points, 0.791 px reprojection) |
| COLMAP time | features 6.7 s, matching 7.7 s, mapper 29.7 s |
| gsplat | 60.0 s training (71 s wall), 55,176 Gaussians, 0.16 GB peak |
| capture | 90 keyframes in 34.7 s (2.59 per s); phone stream 26.04 fps received, 20.51 fps processed, 191 frames overwritten before processing; 0 index gaps; longest gap between keyframes 1141 ms |
| link | 1.39 Mbps of keyframes to the laptop |
| bytes per keyframe | 66,491 B (mean original JPEG) |
| Pi per-frame p50 / p95 (ms) | receive 35.3 / 66.9, decode 33.5 / 55.4, sharpness 8.1 / 11.4, diff 0.41 / 0.59, select 0.007 / 0.012, forward (keyframes) 0.18 / 0.33 |
| Pi temperature | 43.5 °C start, 48.3 °C right after capture, 49.4 °C highest 30 s sample; throttled 0x50000 (sticky bits from a boot-time undervoltage, before this run); no current-state bits set |
| camera-to-view latency | **not measured**. There are no per-frame laptop receive timestamps in v0; a latency proxy comes later. |

## Reproducibility
Default mode reuses the frozen model, so the poses and points are identical every time (det1 and det2 both used cameras/images/points3D with the same sha256 as walk1, 90/90 registered, 6,457 points).

| run | mode | registered | points | PSNR | SSIM | LPIPS | Gaussians |
|---|---|---|---|---|---|---|---|
| walk1 | full (source of frozen model) | 90/90 | 6,457 | 27.515 | 0.8902 | 0.1699 | 55,176 |
| det1 | default (frozen) | 90/90 | 6,457 | 27.450 | 0.8909 | 0.1664 | 55,176 |
| det2 | default (frozen) | 90/90 | 6,457 | 27.674 | 0.8900 | 0.1682 | 55,176 |
| full1 | --full | 90/90 | 6,445 | 27.648 | 0.8893 | 0.1680 | 55,076 |
| full2 | --full | 90/90 | 6,448 | 27.921 | 0.8912 | 0.1666 | 55,106 |
| full3 | --full | 90/90 | 6,430 | 28.142 | 0.8936 | 0.1640 | 54,949 |

- **Default (frozen) path, det1 vs det2:** PSNR differs by 0.224 dB (27.450 to 27.674), SSIM by 0.0009, LPIPS by 0.0018. The Gaussian count is identical (55,176). This misses the ±0.02 dB target: with the same seed (42) and the same model, the remaining spread comes from nondeterministic CUDA kernels in gsplat training. Nothing was tuned to change it.
- **--full path, full1 to full3 (tolerance for full runs from frames):** all 90/90 registered. Points 6,430 to 6,448 (spread 18). PSNR 27.648 to 28.142 dB (spread 0.494 dB). SSIM 0.8893 to 0.8936 (spread 0.0043). LPIPS 0.1640 to 0.1680 (spread 0.0040). Gaussians 54,949 to 55,106 (spread 157). A later full run should be judged against this measured spread, not against a single number.

## Measurement protocol (accepted 2027-01-01)
- Training on the frozen `colmap/sparse0` is not bit-deterministic. Nondeterministic gsplat CUDA kernels give about 0.22 dB of PSNR spread with an identical model and seed.
- Every comparison runs 3 trainings on the frozen sparse0 (`run_all.sh` default mode). Report the mean and the range.
- v0 reference (default mode): 27.515, 27.450 and 27.674 dB, so the mean is **27.546 dB** and the range 0.224 dB.
- A change counts as better only if its 3-run mean beats 27.546 dB by more than about 0.25 dB. Otherwise report "no measurable change".
- Pi timing changes, such as the NEON kernel, are judged on per-stage p50/p95 ms over the same frames, not on PSNR.

## Known limits
- **Decode dominates the Pi.** stb_image takes about 33 ms per frame (p50), which limits processing to about 20.5 fps and drops about 21% of the stream frames before processing. OpenCV, which uses libjpeg-turbo, needs `sudo apt install libopencv-dev` on the Pi.
- **The laptop screen was in view and showing changing content during the scan; future scans should keep screens out of frame.**
- **Latency is not measured.** There are no per-frame laptop receive timestamps; a proxy (Pi receive to laptop receive) comes later.
- The validation views come from the same walk, every 8th frame, so this is not a held-out trajectory.
- **The Pi supply is the Anker charger with the Ugreen cable**, not the official PSU. It showed an undervoltage dip at boot.
- The gsplat checkout carries an optional `GS_VAL_NAMES` patch in `examples/datasets/colmap.py`. It's inactive unless that environment variable is set, and it wasn't set here.
- The static capture (tag `v0-static`, original private commit ba96209: 82/90 registered, 22.034 dB) is reference only and is not this baseline.

## Reproduce
From the laptop's WSL: `bash $ROOT/phone-3d-scanner/src/run_all.sh [--full] [tag]`. This checks `frames.sha256`, rebuilds from `frames/` into `$ROOT/bv0_work/<tag>` and `$ROOT/bv0_results/<tag>`, and logs to `logs/run_all_<tag>.log`. Without `--full` it reuses `colmap/sparse0/`. A new capture is `bash src/capture.sh <phone_ip>` (it overwrites `frames/`, so do it on a branch). Checkpoints and PLYs aren't in git; see `results/artifacts.txt`.
