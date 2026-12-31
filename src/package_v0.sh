#!/bin/bash
# Freeze baseline v0: versions, config, logs, metrics, BASELINE.md, git commit + tag.
ROOT=${ROOT:-$HOME/3dgs}
B=${B:-$ROOT/phone-3d-scanner}; OUT=$ROOT/bv0_results/v0; W=$ROOT/bv0_work/v0
source ${CONDA_SH:-$HOME/miniconda3/etc/profile.d/conda.sh}; cd $B
cp $W/colmap_*.log logs/ 2>/dev/null; cp ~/bv0_viewer.log logs/viewer.log 2>/dev/null
cp $OUT/stats/val_step4999.json results/val_step4999.json; cp $OUT/stats/train_step4999_rank0.json results/train_step4999.json
# room renders are not kept in this repo
{ echo "== Pi (<pi-host>)"; ssh -o BatchMode=yes ${PI_SSH:?set PI_SSH} 'grep PRETTY /etc/os-release; uname -srm; g++ --version | head -1; echo "OpenCV: not installed (pkg-config opencv4 not found); JPEG decode via stb_image.h"'
  echo "stb_image.h sha256: $(sha256sum src/stb_image.h | cut -d" " -f1)"
  echo "== Laptop"; conda activate colmap; colmap -h 2>&1 | grep -m1 -i "colmap"
  conda activate gs; python -c "import torch,gsplat;print('torch',torch.__version__,'cuda',torch.version.cuda,'gsplat',gsplat.__version__)"
  nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader
  echo "WSL: $(uname -sr)"; echo "gsplat repo: $(cd ${GSPLAT:-$ROOT/gsplat} && git describe --tags --always) (examples/datasets/colmap.py has the optional GS_VAL_NAMES split patch; unused here)"; } > versions.txt 2>&1
python3 - <<'PY'
import csv, json, os, re
B = os.environ.get("B") or os.path.join(os.environ.get("ROOT", os.path.expanduser("~/3dgs")), "phone-3d-scanner")
r = list(csv.DictReader(open(B + "/logs/pi_stage_ms.csv")))
def q(v, p): v = sorted(v); return v[min(len(v) - 1, int(p * len(v)))]
lines = ["stage,p50_ms,p95_ms,max_ms"]
for k in ["recv_ms", "decode_ms", "sharp_ms", "diff_ms", "select_ms", "fwd_ms"]:
    v = [float(x[k]) for x in r]; lines.append(f"{k},{q(v,.5):.3f},{q(v,.95):.3f},{max(v):.3f}")
kept = [x for x in r if x["kept"] == "1"]
fv = [float(x["fwd_ms"]) for x in kept]; lines.append(f"fwd_ms_keyframes_only,{q(fv,.5):.3f},{q(fv,.95):.3f},{max(fv):.3f}")
open(B + "/results/pi_stage_summary.csv", "w").write("\n".join(lines) + "\n")
grab = open(B + "/logs/pi_grab_out.txt").read().replace("\r", "\n")
g = dict(re.findall(r"(\w+)=([\d.]+)", grab.split("GRAB_SUMMARY")[1]))
rl = open(B + "/logs/run_all_v0.log").read()
reg = re.search(r"REGISTERED=(\d+)/(\d+)", rl).groups(); ct = dict(re.findall(r"(\w+_s)=([\d.]+)", rl.split("COLMAP_TIMES")[1].split("\n")[0]))
v = json.load(open(B + "/results/val_step4999.json")); t = json.load(open(B + "/results/train_step4999.json"))
kb = sum(int(x["bytes"]) for x in kept) / len(kept)
temps = [float(m) for m in re.findall(r"temp=([\d.]+)", open(B + "/logs/pi_temp_throttle.txt").read())]
row = dict(psnr=round(v["psnr"], 3), ssim=round(v["ssim"], 4), lpips=round(v["lpips"], 4), train_s=round(t["ellipse_time"], 1), gaussians=t["num_GS"],
           registered=int(reg[0]), total=int(reg[1]), keyframes=int(g["keyframes"]), capture_s=float(g["seconds"]), rx_fps=float(g["rx_fps"]), proc_fps=float(g["proc_fps"]),
           kf_per_s=float(g["kf_per_s"]), received=int(g["received"]), processed=int(g["processed"]), dropped_unprocessed=int(g["dropped_unprocessed"]),
           bytes_per_keyframe=round(kb), pi_peak_c=max(temps), colmap_feature_s=float(ct["feature_s"]), colmap_match_s=float(ct["match_s"]), colmap_mapper_s=float(ct["mapper_s"]),
           latency="not measured (no per-frame laptop receive timestamps in v0)")
w = csv.DictWriter(open(B + "/results/metrics.csv", "w"), fieldnames=list(row)); w.writeheader(); w.writerow(row)
print(json.dumps(row)); print(open(B + "/results/pi_stage_summary.csv").read())
PY
