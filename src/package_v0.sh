#!/bin/bash
# Freeze baseline v0 (walked capture): versions, logs, stats, render. Does not commit or tag.
ROOT=${ROOT:-$HOME/3dgs}
B=${B:-$ROOT/phone-3d-scanner}; OUT=$ROOT/bv0_results/walk1; W=$ROOT/bv0_work/walk1
source ~/miniconda3/etc/profile.d/conda.sh; cd $B
cp $W/colmap_*.log logs/ 2>/dev/null
cp $OUT/stats/val_step4999.json results/val_step4999.json; cp $OUT/stats/train_step4999_rank0.json results/train_step4999.json
# room renders are not kept in this repo
{ echo "Not in git (see .gitignore). size_bytes sha256 path"
  for f in $OUT/ckpts/ckpt_4999_rank0.pt $OUT/ply/point_cloud_4999.ply; do echo "$(stat -c %s $f) $(sha256sum $f | cut -d' ' -f1) ${f#$ROOT/}"; done; } > results/artifacts.txt
cat results/artifacts.txt
