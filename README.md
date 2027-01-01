# phone-3d-scanner

Phone-camera 3D scanner: an Android phone streams video to a Raspberry Pi 3B+, which picks keyframes and forwards them over Wi-Fi to a laptop that builds a live-oriented 3D Gaussian Splatting (3DGS) map.

This repository is the privacy-scrubbed export of **baseline v0** (library-only pipeline). Room photos, captured frames, renders, checkpoints, PLY files and COLMAP models are **not** included. Large artifacts are listed by sha256 and size in [results/artifacts.txt](results/artifacts.txt).

## Pipeline

1. **Phone.** Android phone running IP Webcam, 1280x720 MJPEG stream (`http://<PHONE_IP>:8080/video`). The camera input is swappable.
2. **Raspberry Pi 3B+.** C++ keyframe grabber (`src/pi_grab.cpp`):
   - a receive thread splits the MJPEG stream on JPEG markers and keeps only the newest frame;
   - stb_image decodes the frame to grayscale, then a 320x240 box downscale;
   - Laplacian-variance sharpness with an adaptive threshold (0.7x the rolling median);
   - mean absolute difference against the last keyframe;
   - the original JPEG bytes of each kept keyframe are forwarded to the laptop over TCP.
3. **Wi-Fi** to the laptop receiver (`src/laptop_recv.cpp`), which saves `frames/`.
4. **Laptop.** `src/run_all.sh`:
   - downscale to 960x540 (Lanczos, JPEG q95);
   - COLMAP 4.2.1, SIMPLE_RADIAL, single camera, sequential matcher (overlap 10);
   - gsplat 1.5.3 MCMC, 5k steps.

`stb_image.h` is not vendored. It comes from https://github.com/nothings/stb and is fetched separately:

```bash
curl -L -o src/stb_image.h https://raw.githubusercontent.com/nothings/stb/master/stb_image.h
```

## Hardware

- Raspberry Pi 3 Model B+ (32-bit Raspbian 13), edge gateway
- Dell G15, NVIDIA GeForce RTX 4060 Laptop GPU, 8 GB
- Android phone (Samsung) running IP Webcam; any phone that serves MJPEG can replace it

## How to run

Paths use `ROOT` (default `$HOME/3dgs`). Put this repo at `$ROOT/phone-3d-scanner` and a gsplat checkout at `$ROOT/gsplat`. Replace the placeholders with your own addresses. SSH to the Pi is key-only.

```bash
# Pi: copy src/pi_grab.cpp and src/stb_image.h to ~/bv0, then build
g++ -O2 -std=c++17 -pthread -march=armv8-a -mfpu=neon-fp-armv8 -mfloat-abi=hard -Wno-psabi -o ~/bv0/pi_grab ~/bv0/pi_grab.cpp

# Laptop: build the receiver
mkdir -p build && g++ -O2 -std=c++17 -o build/laptop_recv src/laptop_recv.cpp

# Optional, on the Pi: find the phone
SUBNET=<first three octets> bash src/find_phone.sh

# Capture (overwrites frames/)
PHONE_IP=<PHONE_IP> PI_IP=<PI_IP> PI_SSH=<pi-user>@<pi-host> bash src/capture.sh

# Rebuild the map from frames/
bash src/run_all.sh walk1          # default: reuse frozen colmap/sparse0 if present
bash src/run_all.sh --full walk1   # re-run COLMAP from frames/
```

The frozen COLMAP model is not in this repository (it contains room geometry). Without it, use `--full`. More commands: [src/COMMANDS.txt](src/COMMANDS.txt). Details and known limits: [BASELINE.md](BASELINE.md).

## Baseline v0 numbers (walked capture)

| metric | value |
|---|---|
| COLMAP registered | 90 / 90 |
| val PSNR / SSIM / LPIPS | 27.52 dB / 0.890 / 0.170 |
| Gaussians | 55,176 |
| capture | 90 keyframes in 34.7 s, 1.39 Mbps |
| Pi decode p50 | 33.5 ms |
| Pi peak temperature | 49.4 °C |
| camera-to-view latency | measured 2027-01-01: 211–220 ms p50 at 720p, 178.7 ms p50 at 960x540 ([results](docs/results/latency_2027-01-01.md)) |

The static capture (tag `v0-static`) is reference only: 82/90 registered, PSNR 22.034 dB.

Tags: v0-static and v0-baseline are branches here (the connector can't create tags). They map to local tags de13a4c/87cec63 and original private commits ba96209/4945e94.

## Latency results & Phone→Pi handoff

- **Verified latency sweeps (2027-01-01):** [docs/results/latency_2027-01-01.md](docs/results/latency_2027-01-01.md) — JPEG quality sweep (`q30–q80`), 540p & locked-exposure sweep, method, and stage breakdown (`phone → Pi` is ~145 ms, ~70% of total latency).
- **Phone→Pi handoff brief (PDF):** [docs/handoff/phone_to_pi_handoff.pdf](docs/handoff/phone_to_pi_handoff.pdf) — step-by-step plan, candidate experiments, and definition of done for cutting the ~145 ms phone→Pi segment.
- **Development workspace:** branch `phone-to-pi` (`docs/phone_to_pi/README.md`).

## Measurement protocol

- Training on the frozen COLMAP model is not bit-deterministic (about 0.22 dB PSNR spread from nondeterministic gsplat CUDA kernels, same model and seed).
- Every comparison runs 3 trainings on the frozen sparse model (`run_all.sh` default mode). Report the mean and the range.
- v0 reference: 27.515, 27.450 and 27.674 dB, mean **27.546 dB**, range 0.224 dB.
- A change counts as better only if its 3-run mean beats 27.546 dB by more than about 0.25 dB. Otherwise it is "no measurable change".
- Full runs from frames (`--full`, 3 runs): PSNR spread 0.494 dB. Judge a later full run against that measured spread.
- Pi timing changes are judged on per-stage p50/p95 ms over the same frames, not on PSNR.

See [ROADMAP.md](ROADMAP.md).
