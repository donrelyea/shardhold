
import os
from t2lib import *
C=os.environ.get('CELLS',R+'/cells'); BR=os.environ.get('BLD',R+'/buildings_retint/buildings/')
OUTD=os.environ.get('OUT',R); DECALS=os.environ.get('DECALS','')  # path to decal dir with manifest, or '' for none
DETAIL=os.environ.get('DETAIL','0')=='1'
cache={}
def cell(n):
    if n not in cache:
        p=f'{C}/{n}.png'
        if not os.path.exists(p) and DECALS: p=f'{DECALS}/{n}.png'
        cache[n]=Image.open(p).convert('RGBA')
    return cache[n]
meta=json.load(open(R+'/cells_meta.json'))
MW,MH=20,12
GR,WA,TR,RO=0,1,2,3
terr=np.zeros((MH,MW),int)
river={y:((13,14) if y<4 else (12,13) if y<8 else (11,12)) for y in range(12)}
for y,(a,b) in river.items(): terr[y,a:b+1]=WA
for y in range(0,3): terr[y,17:20]=WA
terr[3,18:20]=WA
forest=[(x,y) for x in range(0,5) for y in range(0,4)]+[(x,y) for x in range(0,2) for y in range(5,12)]+[(x,y) for x in range(2,7) for y in range(10,12)]
for x,y in forest: terr[y,x]=TR
rocks=[(10,1),(11,1),(11,2),(11,3),(8,10),(9,10),(8,11),(9,11),(10,11)]
for x,y in rocks: terr[y,x]=RO
bridge=np.zeros((MH,MW),bool); bridge[4,12]=bridge[4,13]=True
road=np.zeros((MH,MW),bool)
for x in range(0,12): road[4,x]=True
for x in range(14,20): road[4,x]=True
for y in range(5,10): road[y,6]=True
for x in range(7,11): road[9,x]=True
for y in range(2,4): road[y,8]=True
def inb(x,y): return 0<=x<MW and 0<=y<MH
def flag(a,x,y): return inb(x,y) and a[y,x]
for (x,y) in [(11,4),(14,4)]:
    if terr[y,x]==GR and not bridge[y,x]: road[y,x]=True
def same(x,y,kind):
    if not inb(x,y): return True
    if kind=='rock': return terr[y,x]==RO
    if kind=='road': return road[y,x] or bridge[y,x]
    return terr[y,x]==WA or bridge[y,x]
def amask(x,y,k):
    n,e,s,w=same(x,y-1,k),same(x+1,y,k),same(x,y+1,k),same(x-1,y,k); m=0
    if n:m|=1
    if e:m|=2
    if s:m|=4
    if w:m|=8
    if n and e and same(x+1,y-1,k): m|=16
    if e and s and same(x+1,y+1,k): m|=32
    if s and w and same(x-1,y+1,k): m|=64
    if w and n and same(x-1,y-1,k): m|=128
    return m
img=Image.new('RGBA',(MW*T,MH*T),(0,0,0,255))
def paste_clip(c,dx,dy):
    global img
    x0,y0=max(dx,0),max(dy,0); x1,y1=min(dx+c.width,img.width),min(dy+c.height,img.height)
    if x1<=x0 or y1<=y0: return
    img.alpha_composite(c.crop((x0-dx,y0-dy,x1-dx,y1-dy)),(x0,y0))
def blit(n,tx,ty,nx=0,ny=0):
    c=cell(n); m=meta.get(n,{})
    dx=tx*T+nx; dy=ty*T+ny
    if m.get('anchor')=='bottom':
        if 'pivot' in m: dx=tx*T+T//2-m['pivot'][0]+nx; dy=(ty+1)*T-m['pivot'][1]+ny-2
        else: dx=tx*T+(T-c.width)//2+nx; dy=(ty+1)*T-c.height+ny
    paste_clip(c,dx,dy)
def touches_water(x,y): return any(inb(x+i,y+j) and (terr[y+j,x+i]==WA or bridge[y+j,x+i]) for i in(-1,0,1) for j in(-1,0,1) if i or j)
# building / node footprints (for decal exclusion)
man={b['id']:b for b in json.load(open('/workspace/shardhold-art/repo_bundle/buildings_2x_approved/manifest.json'))['buildings']}
acts=[('human_town_hall',2,6),('human_farm',7,6),('human_watchtower',10,6),('orc_town_hall',14,7),('orc_barracks',17,5),('orc_watchtower',15,5)]
nodes=[('gold_mine',18,9),('quarry',9,2)]
foot=np.zeros((MH,MW),bool)
for bid,tx,ty in acts:
    fw,fh=man[bid]['footprint']; foot[ty:ty+fh,tx:tx+fw]=True
for n,tx,ty in nodes: foot[ty:ty+2,tx:tx+2]=True
DETAIL_N=4; DETAIL_PCT=7
# ground
for y in range(MH):
    for x in range(MW):
        h=vis_hash(x,y)
        if terr[y,x]==WA or bridge[y,x]: blit(f'water_{h%3}',x,y); continue
        g=f'grass_{h%5}'
        if DETAIL and terr[y,x]==GR and not road[y,x]:
            h2=vis_hash(x+977,y+131)
            if h2%100<DETAIL_PCT: g=f'grass_detail_{(h2>>8)%DETAIL_N}'
        blit(g,x,y)
        if terr[y,x]!=GR or road[y,x]: continue
        if h%13!=0 or touches_water(x,y): continue
        blit('dirt',x,y)
for y in range(MH):
    for x in range(MW):
        if terr[y,x]!=RO: continue
        m=amask(x,y,'rock'); suf=''
        if m==255: suf=['','_b','_c','_d'][(vis_hash(x,y)>>5)%4]
        blit(f'rock_{m:03d}{suf}',x,y)
def bside(x,y):
    if flag(bridge,x,y-1): return 'n'
    if flag(bridge,x+1,y): return 'e'
    if flag(bridge,x,y+1): return 's'
    if flag(bridge,x-1,y): return 'w'
    return ''
def wide(x,y,s):
    bx,by=x+{'e':1,'w':-1}.get(s,0),y+{'s':1,'n':-1}.get(s,0)
    return flag(bridge,bx,by-1) or flag(bridge,bx,by+1) if s in 'ew' else flag(bridge,bx-1,by) or flag(bridge,bx+1,by)
for y in range(MH):
    for x in range(MW):
        if not road[y,x]: continue
        s=bside(x,y)
        if s and not wide(x,y,s): blit(f'road_bridge_{s}',x,y)
        else: blit(f'road_{amask(x,y,"road"):03d}',x,y)
def roadish(x,y): return flag(road,x,y) or flag(bridge,x,y)
for y in range(MH):
    for x in range(MW):
        if terr[y,x] not in (GR,TR) or road[y,x] or bridge[y,x]: continue
        for corner,ax,ay,bx,by,cx,cy in [('ne',0,-1,1,0,x+1,y),('nw',0,-1,-1,0,x,y),('se',0,1,1,0,x+1,y+1),('sw',0,1,-1,0,x,y+1)]:
            if not roadish(x+ax,y+ay) or not roadish(x+bx,y+by): continue
            if flag(bridge,x+ax,y+ay) or flag(bridge,x+bx,y+by): continue
            paste_clip(cell(f'road_fillet_{corner}'),cx*T-64,cy*T-64)
for y in range(MH):
    for x in range(MW):
        if terr[y,x]!=WA and not bridge[y,x]: continue
        m=amask(x,y,'shore')
        if m!=255: blit(f'shore_{m:03d}',x,y)
pl=np.asarray(cell('bridge').convert('RGB')).astype(np.float32)
xs=[x for y in range(MH) for x in range(MW) if bridge[y,x]]; ys=[y for y in range(MH) for x in range(MW) if bridge[y,x]]
x0,x1,y0,y1=min(xs)*T,(max(xs)+1)*T,min(ys)*T,(max(ys)+1)*T
a=np.asarray(img).astype(np.float32).copy()
for py in range(y0,y1):
    for px in range(x0,x1):
        across=py-y0; base=pl[py%64,px%64]*(1.0 if across%18>=4 else 0.62); a[py,px,:3]=base; a[py,px,3]=255
rail=np.asarray(cell('bridge').convert('RGB')).astype(np.float32).mean((0,1))*0.62
a[y0:y0+6,x0:x1,:3]=rail; a[y1-6:y1,x0:x1,:3]=rail
# v4c: round corner posts (turned wood, light from top-left, ink rim, cast shadow bottom-right) instead of 12px squares
def post(a,cx,cy,r=7):
    yy,xx=np.mgrid[0:a.shape[0],0:a.shape[1]]
    # cast shadow
    ds=np.sqrt((xx-cx-3)**2+(yy-cy-3)**2); sh=np.clip((r+1.5-ds)/2.0,0,1)*0.5
    a[...,:3]*= (1-sh)[...,None]
    d=np.sqrt((xx-cx)**2+(yy-cy)**2); inside=np.clip(r+0.5-d,0,1)
    dl=np.sqrt((xx-(cx-2.5))**2+(yy-(cy-2.5))**2)/r
    shade=np.clip(1.25-0.55*dl,0.55,1.25)
    col=rail[None,None,:]*1.25*shade[...,None]
    rim=np.clip((d-(r-1.6))/1.2,0,1)[...,None]            # ink rim
    col=col*(1-rim)+rail[None,None,:]*0.28*rim
    cap=np.clip(1-np.sqrt(((xx-(cx-2))/3.2)**2+((yy-(cy-2.2))/2.2)**2),0,1)[...,None]*0.35   # top-left highlight
    col=col+cap*rail[None,None,:]*1.0
    for c in range(3): a[...,c]=a[...,c]*(1-inside)+np.clip(col[...,c],0,255)*inside
a[...,3]=np.where(a[...,3]>0,a[...,3],a[...,3])
for cx,cy in [(x0+6,y0+6),(x1-6,y0+6),(x0+6,y1-6),(x1-6,y1-6)]: post(a,cx,cy)
img=Image.fromarray(a.astype(np.uint8),'RGBA')
# ---- decal scatter (render only; proposal for a world_view _pass_scatter)
def lf_noise(x,y,seed=7,cell_=5):
    # value noise on a coarse lattice, bilinear: clusters with open stretches
    gx,gy=x/cell_,y/cell_; ix,iy=int(np.floor(gx)),int(np.floor(gy)); fx,fy=gx-ix,gy-iy
    def v(i,j): return (vis_hash(i*7+seed*131,j*13+seed*71)%1000)/999.0
    fx=fx*fx*(3-2*fx); fy=fy*fy*(3-2*fy)
    return (v(ix,iy)*(1-fx)+v(ix+1,iy)*fx)*(1-fy)+(v(ix,iy+1)*(1-fx)+v(ix+1,iy+1)*fx)*fy
placed=[]
if DECALS:
    dm=json.load(open(f'{DECALS}/decals.json'))
    def near(kind,x,y):
        for i in(-1,0,1):
            for j in(-1,0,1):
                if (i or j) and inb(x+i,y+j):
                    if kind=='road' and road[y+j,x+i]: return True
                    if kind=='forest' and terr[y+j,x+i]==TR: return True
                    if kind=='water' and (terr[y+j,x+i]==WA or bridge[y+j,x+i]): return True
        return False
    for y in range(MH):
        for x in range(MW):
            if terr[y,x]!=GR or road[y,x] or bridge[y,x] or foot[y,x]: continue
            tags={'open_grass'}
            if near('road',x,y): tags.add('near_road')
            if near('forest',x,y): tags.add('near_forest')
            if near('water',x,y): tags.add('near_water')
            if x>=14: tags.add('orc_territory')
            dens=lf_noise(x,y)
            n=int(max(0.0,dens-0.22)*8.0+((vis_hash(x+3,y+5)%100)/100.0)*0.8)
            if 'near_forest' in tags and (vis_hash(x+11,y+23)%100)<60: n+=1   # v4c: denser forest-edge litter
            cand=[d for d in dm['decals'] if set(d['tags'])&tags]
            # special tags win when present
            spec=[d for d in cand if set(d['tags'])&(tags-{'open_grass'})]
            for k in range(min(n,3)):
                h=vis_hash(x*31+k*7,y*17+k*3)
                pool=spec if (spec and (h>>4)%3!=0) else [d for d in cand if 'open_grass' in d['tags']]
                if not pool: continue
                d=pool[(h>>6)%len(pool)]
                px=x*T+10+(h%44); py=y*T+14+((h>>10)%44)
                placed.append((py,d['name'],px,py))
    print('decals placed',len(placed))
    placed.sort()
    for _,nm,px,py in placed:
        c=cell(nm); d=next(dd for dd in dm['decals'] if dd['name']==nm)
        paste_clip(c,px-d['pivot'][0],py-d['pivot'][1])
TREE_EDGE=['tree_round_0','tree_round_1','tree_round_2','tree_round_3','tree_round_4','tree_small_0','tree_small_1','tree_big_0']
ROCK_BOULDER=[0,1,3,5]
def tree_at(x,y): return inb(x,y) and terr[y,x]==TR
def rock_nearby(x,y): return any(inb(x+i,y+j) and terr[y+j,x+i]==RO for i in(-1,0,1) for j in(-1,0,1) if i or j)
chosen={}
for y in range(MH):
    for x in range(MW):
        if terr[y,x]==WA or bridge[y,x]: continue
        h=vis_hash(x,y)
        if h%3==0:
            v=-1
            if terr[y,x]==RO: v=ROCK_BOULDER[(h>>4)%4]
            elif terr[y,x]==GR and not road[y,x] and rock_nearby(x,y): v=2+((h>>3)%3)
            if v>=0: blit(f'boulder_loose_{v}',x,y,(h%9)-4,0)
        if terr[y,x]!=TR: continue
        if tree_at(x,y-1) and tree_at(x+1,y) and tree_at(x,y+1) and tree_at(x-1,y):
            blit(f'canopy_fill_{(h>>3)%4}',x,y,(h%11)-5,0); continue
        v=(h>>2)%8
        if v>=5 and ((h>>9)%2)==1: v=h%5
        l=chosen.get((x-1,y),-1); u=chosen.get((x,y-1),-1)
        for _ in range(8):
            if l!=v and u!=v: break
            v=(v+1)%8
        chosen[(x,y)]=v
        blit(TREE_EDGE[v],x,y,((h>>7)%17)-8,((h>>12)%7)-3)
ground=img.copy()
items=[]
for bid,tx,ty in acts:
    b=man[bid]; fw,fh=b['footprint']; im=Image.open(BR+bid+'.png').convert('RGBA'); px,py=b['pivot']
    items.append(((ty+fh)*T,im,int((tx+fw/2)*T-px),(ty+fh)*T-py))
for n,tx,ty in nodes:
    im=cell(n); px,py=meta[n]['pivot']; items.append(((ty+2)*T,im,(tx+1)*T-px,(ty+2)*T-py))
for _,im,x,y in sorted(items,key=lambda t:t[0]): img.alpha_composite(im,(x,y))
SUF=os.environ.get('SUF','')
frame=img.crop((0,48,1280,768)).convert('RGB'); frame.save(f'{OUTD}/proof_1280x720{SUF}.png')
frame.crop((520,120,1160,480)).save(f'{OUTD}/proof_crop_640x360{SUF}.png')
ground.crop((0,48,1280,768)).convert('RGB').save(f'{OUTD}/proof_ground_only{SUF}.png')
print('ok', len(placed),'decals')
