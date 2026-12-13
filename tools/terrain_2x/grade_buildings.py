
#!/usr/bin/env python3
"""Grade building copies (retinted-skirt versions) with the shared grade(). Originals untouched.
usage: python3 grade_buildings.py --out graded_v4/buildings --lift .. --curve .. --sat .. [--toe --pivot --olive --local --radius --cap] [--sheets]"""
import argparse, os, json
from PIL import Image
from grade_terrain import grade
HERE=os.path.dirname(os.path.abspath(__file__))
ap=argparse.ArgumentParser(); ap.add_argument('--out',required=True); ap.add_argument('--lift',type=float,required=True)
ap.add_argument('--curve',type=float,default=0.5); ap.add_argument('--sat',type=float,default=0.06)
for k,dv in [('toe',0.0),('pivot',0.35),('olive',0.0),('local',0.0),('radius',3.0)]: ap.add_argument('--'+k,type=float,default=dv)
ap.add_argument('--cap',type=float,default=None); ap.add_argument('--ohue',type=float,default=0); ap.add_argument('--cool',type=float,default=0); ap.add_argument('--sheets',action='store_true')
o=ap.parse_args(); dst=os.path.join(HERE,o.out); os.makedirs(dst,exist_ok=True)
kw=dict(toe=o.toe,pivot=o.pivot,olive=o.olive,local=o.local,radius=o.radius,cap=o.cap,ohue=o.ohue,cool=o.cool)
for f in sorted(os.listdir(HERE+'/buildings_retint/buildings')):
    grade(Image.open(HERE+'/buildings_retint/buildings/'+f),o.lift,o.curve,o.sat,**kw).save(os.path.join(dst,f))
if o.sheets:
    sd=dst.rstrip('/')+'_sheets'; os.makedirs(sd,exist_ok=True)
    for f in sorted(os.listdir(HERE+'/buildings_retint/sheets')):
        grade(Image.open(HERE+'/buildings_retint/sheets/'+f),o.lift,o.curve,o.sat,**kw).save(os.path.join(sd,f))
json.dump(vars(o),open(dst.rstrip('/')+'_params.json','w'),indent=2)
print('ok',dst)
