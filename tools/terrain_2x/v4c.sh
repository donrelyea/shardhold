#!/bin/bash
# usage: v4c.sh OUTDIR [LIFT] [extra grade_terrain args]
# v4-clean grade. ONE knob for the yellow cast: COOL (env or edit default). 0 = v4 white point, 0.06 gentle, 0.12 strong.
set -e; cd "$(dirname "$0")"; O=$1; LIFT=${2:-0.66}; shift 2 || true
COOL=${COOL:-0.16}
COM="--curve 0.6 --toe 0.30 --pivot 0.25 --olive 0.42 --ohue 16 --cap 236 --cool $COOL"
rm -rf $O; python3 grade_terrain.py --out $O --lift $LIFT $COM --sat 0.1 --src cells,cells_extra --road-dark 0.21 --road-contrast 0.6 --road-warm 0.05 "$@" >/dev/null
python3 grade_buildings.py --out $O/buildings --lift $LIFT --sat 0.08 $COM --local 0.6 --radius 3 --sheets >/dev/null
python3 - <<PY
import os,shutil
from PIL import Image
from grade_terrain import grade
os.makedirs('$O/decals',exist_ok=True)
for f in os.listdir('decals_src'):
  if f.endswith('.png'): grade(Image.open('decals_src/'+f),$LIFT,0.6,0.1,toe=0.30,pivot=0.25,olive=0.42,ohue=16,cap=236,cool=$COOL).save('$O/decals/'+f)
shutil.copy('decals_src/decals.json','$O/decals/decals.json')
PY
E="CELLS=$PWD/$O/cells BLD=$PWD/$O/buildings/ OUT=$PWD/$O"
env $E python3 render_proof.py >/dev/null
env $E DECALS=$PWD/$O/decals DETAIL=1 SUF=_decals python3 render_proof.py | grep placed
python3 stats.py $O
