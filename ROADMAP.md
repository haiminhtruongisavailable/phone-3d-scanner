# Roadmap

Rule: one change at a time.

A quality change counts only if the mean of 3 trainings on the frozen sparse model beats 27.55 dB by more than about 0.25 dB. Otherwise report "no measurable change".

Speed changes are compared on the same frames and settings, reporting milliseconds and speedup.

## Order

1. End-to-end latency.
2. Pi JPEG decode with libjpeg-turbo/OpenCV vs stb_image.
3. Fused NEON sharpness+diff kernel, target >= 1.25x vs OpenCV.
4. C++ MJPEG pass-through.
5. Full-room capture.
6. MASt3R-SLAM prior (8 GB, about 64 keyframes).
7. CUDA rasterizer kernel.
