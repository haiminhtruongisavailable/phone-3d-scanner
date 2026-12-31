#!/bin/bash
# baseline v0 (walked capture): rebuild the map from frames/ alone.
# usage: bash run_all.sh [--full] [out_tag=run]
#   default: reuse the frozen COLMAP model colmap/sparse0/ (deterministic poses)
#   --full:  re-run COLMAP feature extraction, matching and mapping from frames/
# ROOT defaults to $HOME/3dgs (repo at $ROOT/phone-3d-scanner, gsplat at $ROOT/gsplat, work in $ROOT/bv0_work, results in $ROOT/bv0_results).
# (no set -u: conda activate scripts use unset vars)
ROOT=${ROOT:-$HOME/3dgs}
B=${B:-$ROOT/phone-3d-scanner}; FULL=0; TAG=run
for a in "$@"; do
  case "$a" in
    --full) FULL=1 ;;
    -*) echo "unknown option $a"; exit 2 ;;
    *) TAG=$a ;;
  esac
done
W=$ROOT/bv0_work/$TAG; OUT=$ROOT/bv0_results/$TAG
FROZEN=$B/colmap/sparse0
source ${CONDA_SH:-$HOME/miniconda3/etc/profile.d/conda.sh}
rm -rf $W $OUT; mkdir -p $W/images $W/sparse $B/logs
LOG=$B/logs/run_all_$TAG.log; exec > >(tee "$LOG") 2>&1
echo "[run_all $TAG] $(date '+%F %T %Z') mode=$([ $FULL = 1 ] && echo full || echo frozen)"
(cd $B/frames && sha256sum -c --quiet ../frames.sha256) && echo "frames sha256 OK"
conda activate gs
python - "$B/frames" "$W/images" <<'PY'
import sys, glob, os
from PIL import Image
fs = sorted(glob.glob(sys.argv[1] + "/*.jpg"))
for f in fs:
    im = Image.open(f).convert("RGB"); s = 960 / im.width
    im.resize((960, round(im.height * s)), Image.LANCZOS).save(sys.argv[2] + "/" + os.path.basename(f), quality=95)
print("resized", len(fs), "->", Image.open(sys.argv[2] + "/" + os.path.basename(fs[0])).size)
PY
cd $W; TOTAL=$(ls images | wc -l)
if [ $FULL = 1 ]; then
  conda activate colmap; T=$(date +%s.%N)
  colmap feature_extractor --database_path database.db --image_path images --ImageReader.single_camera 1 --ImageReader.camera_model SIMPLE_RADIAL > colmap_feat.log 2>&1; T1=$(date +%s.%N)
  colmap sequential_matcher --database_path database.db --SequentialMatching.overlap 10 > colmap_match.log 2>&1; T2=$(date +%s.%N)
  colmap mapper --database_path database.db --image_path images --output_path sparse > colmap_map.log 2>&1; T3=$(date +%s.%N)
  printf "COLMAP_TIMES feature_s=%.1f match_s=%.1f mapper_s=%.1f\n" $(echo "$T1-$T" | bc) $(echo "$T2-$T1" | bc) $(echo "$T3-$T2" | bc)
  BEST=""; BN=0
  for m in sparse/*/; do n=$(colmap model_analyzer --path $m 2>&1 | grep -i "Registered images" | grep -o "[0-9]*$"); [ "${n:-0}" -gt "$BN" ] && BN=$n && BEST=$m; done
  [ -n "$BEST" ] && [ "$BEST" != "sparse/0/" ] && { mv sparse/0 sparse/0_small; mv $BEST sparse/0; }
else
  [ -f $FROZEN/images.bin ] || { echo "STOP: frozen model $FROZEN missing"; exit 4; }
  mkdir -p sparse/0; cp $FROZEN/* sparse/0/
  echo "COLMAP skipped: reusing frozen model $FROZEN ($(cd $FROZEN && sha256sum cameras.bin images.bin points3D.bin | cut -c1-12 | tr '\n' ' '))"
  conda activate colmap
fi
BN=$(colmap model_analyzer --path sparse/0 2>&1 | grep -i "Registered images" | grep -o "[0-9]*$"); BN=${BN:-0}
colmap model_analyzer --path sparse/0 2>&1 | grep -iE "Registered|Points|reprojection" | sed 's/^.*\] //'
echo "REGISTERED=$BN/$TOTAL"
[ "$BN" -lt 30 ] && { echo "STOP: fewer than 30 frames registered"; exit 3; }
conda activate gs; cd ${GSPLAT:-$ROOT/gsplat}/examples; T=$(date +%s)
python simple_trainer.py mcmc --data_dir $W --data_factor 1 --test_every 8 --result_dir $OUT --max_steps 5000 --eval_steps 5000 --save_steps 5000 --strategy.cap-max 1000000 --opacity_reg 0.01 --scale_reg 0.01 --random_bkgd --disable_viewer --save_ply --ply_steps 5000 > $B/logs/train_$TAG.log 2>&1
echo "[train exit=$? wall_s=$(( $(date +%s)-T ))]"; cat $OUT/stats/*.json; echo
echo "REG=$BN TOTAL=$TOTAL OUT=$OUT"
