#!/usr/bin/env python3
"""pack_sheets.py CELLS_DIR OUT_DIR [DECALS_DIR]
Packs graded 2x cells into the repo-compatible sheets:
  OUT/art/sheets/terrain_2x.png  + OUT/data/art/terrain_2x.json          (legacy names from data/art/terrain.json, + grass_detail_0..3, tile_size 64)
  OUT/art/sheets/terrain_organic_2x.png + OUT/data/art/terrain_organic_2x.json  (same cell names as terrain_organic.json, pivots in source px)
  OUT/art/sheets/decals_2x.png   + OUT/data/art/decals_2x.json            (names, rects, sizes, pivots, categories, placement tags)
"""
import sys, os, json
from PIL import Image
HERE=os.path.dirname(os.path.abspath(__file__))
C=sys.argv[1]; OUT=sys.argv[2]; DEC=sys.argv[3] if len(sys.argv)>3 else None
cells=json.load(open(os.path.join(HERE,'cells_meta.json')))
cells['bridge']=dict(anchor='top',w=64,h=64)
for k in range(4): cells[f'grass_detail_{k}']=dict(anchor='top',w=64,h=64)
os.makedirs(OUT+'/art/sheets',exist_ok=True); os.makedirs(OUT+'/data/art',exist_ok=True)
legacy={'grass_0':'grass_0','grass_1':'grass_1','grass_2':'grass_2','grass_3':'grass_3','grass_4':'grass_4','dirt':'dirt',
 'water_0':'water_0','water_1':'water_1','water_2':'water_2','water_3':'water_3','rock':'rock_255','rock_1':'rock_255_b','gold':'grass_1','stone':'grass_2','bridge':'bridge',
 'shore_n':'shore_110','shore_e':'shore_205','shore_s':'shore_155','shore_w':'shore_055','shore_ne':'shore_239','shore_nw':'shore_127','shore_se':'shore_223','shore_sw':'shore_191',
 'shore_outer_ne':'shore_239','shore_outer_nw':'shore_127','shore_outer_se':'shore_223','shore_outer_sw':'shore_191',
 'tree_0':'tree_round_0','tree_1':'tree_round_2','tree_2':'tree_round_4','road':'road_015',
 'boulder_0':'boulder_loose_0','boulder_1':'boulder_loose_1','boulder_2':'boulder_loose_2','boulder_3':'boulder_loose_3',
 'tree_wide_0':'tree_round_0','tree_wide_1':'tree_round_1','tree_wide_2':'tree_round_2','tree_wide_3':'tree_round_3','tree_wide_4':'tree_round_4',
 'gold_mine':'gold_mine','quarry':'quarry',
 'grass_detail_0':'grass_detail_0','grass_detail_1':'grass_detail_1','grass_detail_2':'grass_detail_2','grass_detail_3':'grass_detail_3'}
organic=[n for n in cells if n.startswith(('tree_','canopy_fill','stump','boulder_loose','road_bridge','road_fillet','rock_','shore_','road_')) and n!='bridge']
def pack(names, src_of, fname, folder, width=1024, metas=None):
    x=y=rowh=0; recs=[]; ims=[]
    order=sorted(names,key=lambda n:(-Image.open(f'{folder}/{src_of(n)}.png').height, n))
    for n in order:
        im=Image.open(f'{folder}/{src_of(n)}.png').convert('RGBA')
        if x+im.width>width: x=0; y+=rowh; rowh=0
        ims.append((im,x,y)); meta=(metas or cells)[src_of(n)]
        rec=dict(name=n,x=x,y=y,w=im.width,h=im.height)
        if metas is None: rec['anchor']=meta.get('anchor','top')
        if 'pivot' in meta: rec['pivot']=meta['pivot']
        recs.append(rec); x+=im.width; rowh=max(rowh,im.height)
    H=y+rowh; sheet=Image.new('RGBA',(width,H),(0,0,0,0))
    for im,xx,yy in ims: sheet.alpha_composite(im,(xx,yy))
    sheet.save(f'{OUT}/art/sheets/{fname}.png',optimize=True); return recs,sheet.size
lr,ls=pack(list(legacy),lambda n:legacy[n],'terrain_2x',C)
json.dump(dict(schema=1,kind='terrain',file='res://art/sheets/terrain_2x.png',tile_size=64,tiles=sorted(lr,key=lambda r:list(legacy).index(r['name']))),open(OUT+'/data/art/terrain_2x.json','w'),indent=2)
orr,os_=pack(organic,lambda n:n,'terrain_organic_2x',C)
json.dump(dict(schema=1,kind='terrain_organic',file='res://art/sheets/terrain_organic_2x.png',tile_size=64,size=list(os_),tiles=sorted(orr,key=lambda r:r['name'])),open(OUT+'/data/art/terrain_organic_2x.json','w'),indent=2)
msg=f'terrain_2x {ls} {len(lr)} tiles; organic {os_} {len(orr)} tiles'
if DEC:
    dm=json.load(open(DEC+'/decals.json')); metas={d['name']:d for d in dm['decals']}
    dr,ds=pack(list(metas),lambda n:n,'decals_2x',DEC,width=512,metas=metas)
    bym={d['name']:d for d in dm['decals']}
    for r in dr: d=bym[r['name']]; r['pivot']=d['pivot']; r['tags']=d['tags']; r['category']=d['category']
    json.dump(dict(schema=1,kind='decals',file='res://art/sheets/decals_2x.png',tile_size=64,size=list(ds),
        light='top-left',shadow='soft #3A2A3A, offset +2,+2 baked in',pivot='ground contact point, px from the decal rect top-left',
        tags=dm['tags'],decals=sorted(dr,key=lambda r:r['name'])),open(OUT+'/data/art/decals_2x.json','w'),indent=2)
    msg+=f'; decals {ds} {len(dr)}'
print(msg)
