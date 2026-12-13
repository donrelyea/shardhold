
#!/usr/bin/env python3
"""Cut Shardhold ground decals from gen/decals1.jpg + gen/decals2.jpg (4x4 grids on magenta),
add a tiny soft contact shadow to the bottom-right (light from top-left), write decals_src/ + decals.json,
and build rare seamless grass detail tiles into cells_extra/ (borders identical to grass_0)."""
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from t2lib import *
from PIL import Image, ImageFilter, ImageDraw
OUT=R+'/decals_src'; os.makedirs(OUT,exist_ok=True); os.makedirs(R+'/cells_extra',exist_ok=True)
A1=key_cut(G+'/decals1.jpg',thr=70,erode=1); A2=key_cut(G+'/decals2.jpg',thr=70,erode=1)
BX={1:label_parts(A1,minpx=400,s=3),2:label_parts(A2,minpx=400,s=3)}
def cellimg(A,r,c):
    sh=1 if A is A1 else 2
    bs=[b for b in BX[sh] if r*256<=(b[1]+b[3])/2<(r+1)*256 and c*256<=(b[0]+b[2])/2<(c+1)*256]
    x0=min(b[0] for b in bs); y0=min(b[1] for b in bs); x1=max(b[2] for b in bs); y1=max(b[3] for b in bs)
    return tight(Image.fromarray(A[y0:y1,x0:x1].copy(),'RGBA'))
# name, sheet, row, col, max w, max h, tags, flat(no raised shadow)
SPEC=[('pebbles_0',1,0,0,30,22,['open_grass','near_road'],0),('pebbles_1',1,0,1,36,26,['open_grass'],0),
 ('pebbles_2',1,0,2,34,24,['open_grass','near_water'],0),('pebbles_3',2,3,1,26,18,['open_grass','near_road'],0),
 ('pebbles_4',2,3,0,30,22,['open_grass','orc_territory'],0),('pebbles_5',2,3,3,22,16,['open_grass','near_water','near_road'],0),
 ('tuft_0',1,1,0,26,20,['open_grass','near_water'],0),('tuft_1',1,1,1,30,24,['open_grass'],0),('tuft_2',1,1,2,28,20,['open_grass','near_forest'],0),
 ('tuft_3',1,1,3,30,22,['open_grass','near_water'],0),('tuft_4',1,2,2,24,20,['open_grass'],0),('tuft_5',1,2,3,28,22,['open_grass','near_forest'],0),
 ('flowers_0',1,3,0,26,24,['open_grass'],0),('flowers_1',1,3,1,28,26,['open_grass','near_water'],0),
 ('flowers_2',1,3,2,28,26,['open_grass','near_forest'],0),('flowers_3',1,3,3,26,24,['open_grass'],0),
 ('twig_0',2,0,0,28,12,['near_forest'],0),('twig_1',2,0,1,34,16,['near_forest','orc_territory'],0),('twig_2',2,0,2,26,12,['near_forest','near_road'],0),
 ('skull_0',2,1,0,32,26,['orc_territory'],0),('bones_0',2,1,1,34,26,['orc_territory'],0),('skull_1',2,1,2,32,22,['orc_territory'],0),

 ('mushrooms_0',2,0,3,22,22,['near_forest'],0),('moss_0',2,1,3,40,26,['near_forest','near_water'],1),('mushroom_ring_0',2,2,3,40,26,['near_forest'],1)]
SH=(0x3A,0x2A,0x3A)
def with_shadow(im,flat):
    pad=4; w,h=im.width+pad*2,im.height+pad*2
    c=Image.new('RGBA',(w,h),(0,0,0,0)); al=im.getchannel('A')
    if flat:
        s=Image.new('L',(w,h),0); s.paste(al.point(lambda v:int(v*0.22)),(pad+1,pad+1)); s=s.filter(ImageFilter.GaussianBlur(1.2))
    else:
        s=Image.new('L',(w,h),0); d=ImageDraw.Draw(s)
        ew=im.width*0.8; eh=max(4,im.height*0.28); cx=pad+im.width/2+2.5; cy=pad+im.height-eh*0.35+1.5
        d.ellipse([cx-ew/2,cy-eh/2,cx+ew/2,cy+eh/2],fill=95)
        s.paste(Image.new('L',(w,h),0),(0,0),Image.new('L',(w,h),0)); s=s.filter(ImageFilter.GaussianBlur(2.0))
        # also a faint offset silhouette
        s2=Image.new('L',(w,h),0); s2.paste(al.point(lambda v:int(v*0.30)),(pad+2,pad+2)); s=Image.fromarray(np.maximum(np.asarray(s),np.asarray(s2.filter(ImageFilter.GaussianBlur(1.5)))))
    c.paste(Image.new('RGBA',(w,h),SH+(255,)),(0,0),s); c.alpha_composite(im,(pad,pad))
    return c,pad
man=[]; stamps={}
for nm,sh,r,col,mw,mh,tags,flat in SPEC:
    im=cellimg(A1 if sh==1 else A2,r,col)
    k=min(mw/im.width,mh/im.height); im=im.resize((max(1,round(im.width*k)),max(1,round(im.height*k))),Image.LANCZOS)
    stamps[nm]=im
    c,pad=with_shadow(im,flat); c.save(f'{OUT}/{nm}.png')
    man.append(dict(name=nm,w=c.width,h=c.height,pivot=[pad+im.width//2,pad+im.height-(im.height//2 if flat else 2)],tags=tags,
                    category=nm.rsplit('_',1)[0],source=f'gen/decals{sh}.jpg r{r}c{col}'))

# ---- v4c: procedural paired wheel ruts (two parallel grooves, lit lip on the bottom-right side, light from top-left)
def make_rut(seed, vertical=False, bend=0.0, length=46):
    S=4; W,H=(length*S, 24*S)
    rng=np.random.default_rng(seed); cy=H/2
    img=Image.new('RGBA',(W,H),(0,0,0,0)); d=ImageDraw.Draw(img)
    xs=np.linspace(0.06*W,0.94*W,60); bnd=lambda x: cy+bend*S*np.sin((x/W)*np.pi*1.2-0.4)*3.2
    # worn-earth scuff: soft elongated ellipse, ragged by noise
    yy,xx=np.mgrid[0:H,0:W]; nz=periodic_noise(seed+3,1.0,n=64,terms=5,maxf=3)
    nzi=np.asarray(Image.fromarray(((nz-nz.min())/(np.ptp(nz)+1e-6)*255).astype(np.uint8)).resize((W,H),Image.BICUBIC)).astype(np.float32)/255
    ell=1-np.sqrt(((xx-W/2)/(W*0.47))**2+((yy-(bnd(xx)))/(H*0.42))**2)
    al=np.clip(ell*2.6+(nzi-0.5)*0.9,0,1)*0.80
    sand=np.array([186,150,100],np.float32)*(0.94+0.12*nzi[...,None])
    base=np.dstack([sand,al*255]).astype(np.uint8); img=Image.fromarray(base,'RGBA'); d=ImageDraw.Draw(img)
    gap=7.5*S
    for sgn in(-1,1):
        pts=[(x, bnd(x)+sgn*gap/2+rng.normal(0,0.35*S)) for x in xs]
        # lit lip (bottom-right), groove, shadowed wall (top-left)
        d.line([(x,y+1.7*S) for x,y in pts],fill=(224,190,138,170),width=int(1.4*S))
        d.line([(x,y-1.6*S) for x,y in pts],fill=(88,60,38,175),width=int(1.5*S))
        d.line(pts,fill=(122,86,52,235),width=int(2.6*S))
        d.line([(x,y+0.3*S) for x,y in pts],fill=(96,66,40,220),width=int(1.2*S))
    # cross-hatch tread ticks + pebbles
    for _ in range(9):
        x=rng.uniform(0.12,0.88)*W; y=bnd(x)+rng.uniform(-1,1)*gap*0.5; r=rng.uniform(0.5,1.1)*S
        d.ellipse([x-r,y-r*0.7,x+r,y+r*0.7],fill=(150,122,90,210)); d.ellipse([x-r*0.7,y-r*0.7,x+r*0.3,y],fill=(214,186,146,160))
    # fade tapered ends
    a=np.asarray(img).astype(np.float32); fade=np.clip(np.minimum(xx-0.03*W,0.97*W-xx)/(0.12*W),0,1); a[...,3]*=fade
    img=Image.fromarray(a.astype(np.uint8),'RGBA').filter(ImageFilter.GaussianBlur(0.9)).resize((W//S,H//S),Image.LANCZOS)
    if vertical: img=img.transpose(Image.ROTATE_90)
    return tight(img)
for nm,seed,vert,bend,ln in [('rut_0',11,False,0.0,46),('rut_1',23,False,1.0,44),('rut_2',37,True,-0.8,42)]:
    im=make_rut(seed,vert,bend,ln); stamps[nm]=im
    c,pad=with_shadow(im,True); c.save(f'{OUT}/{nm}.png')
    man.append(dict(name=nm,w=c.width,h=c.height,pivot=[pad+im.width//2,pad+im.height//2],tags=['near_road'],category='rut',source='procedural: paired wheel ruts'))
# ---- v4c: forest-edge variants (flip / rescale of cut sources) so near_forest litter doesn't repeat
VAR=[('mushrooms_1','mushrooms_0',1,0.85,['near_forest']),('mushrooms_2','mushrooms_0',0,1.15,['near_forest','near_water']),
     ('moss_1','moss_0',1,0.8,['near_forest','near_water']),('moss_2','moss_0',0,1.1,['near_forest']),
     ('twig_3','twig_0',1,1.1,['near_forest']),('twig_4','twig_1',1,0.85,['near_forest','orc_territory']),
     ('mushroom_ring_1','mushroom_ring_0',1,0.8,['near_forest'])]
for nm,src,fl,sc,tags in VAR:
    im=stamps[src]
    if fl: im=im.transpose(Image.FLIP_LEFT_RIGHT)
    if sc!=1: im=im.resize((max(1,round(im.width*sc)),max(1,round(im.height*sc))),Image.LANCZOS)
    stamps[nm]=im; flat=nm.startswith(('moss','mushroom_ring'))
    c,pad=with_shadow(im,flat); c.save(f'{OUT}/{nm}.png')
    man.append(dict(name=nm,w=c.width,h=c.height,pivot=[pad+im.width//2,pad+im.height-(im.height//2 if flat else 2)],tags=tags,category=nm.rsplit('_',1)[0],source='variant of '+src))
json.dump(dict(version=1,tile_size=64,light='top-left',shadow='#3A2A3A soft, offset +2,+2',pivot='ground contact point (px from top-left)',
               tags=['open_grass','near_road','near_forest','near_water','orc_territory'],decals=man),open(f'{OUT}/decals.json','w'),indent=1)
# ---- detail grass tiles: grass_0 + interior-only stamps; border ring untouched so it tiles with grass_0..4
base=Image.open(R+'/cells/grass_0.png').convert('RGBA')
def stamp_tile(items):
    t=base.copy()
    for nm,x,y,s in items:
        im=stamps[nm]
        if s!=1: im=im.resize((max(1,round(im.width*s)),max(1,round(im.height*s))),Image.LANCZOS)
        c,pad=with_shadow(im,nm.startswith(('rut','moss')))
        t.alpha_composite(c,(int(x-c.width/2),int(y-c.height/2)))
    # enforce seamless border: blend back to base with interior weight
    w=interior_weight(64,edge=4,ramp=10)
    a=f32(t)*w+f32(base)*(1-w); return Image.fromarray(np.clip(a,0,255).astype(np.uint8),'RGBA')
stamp_tile([('pebbles_3',24,26,0.7),('pebbles_5',42,40,0.8),('pebbles_5',30,44,0.5)]).save(R+'/cells_extra/grass_detail_0.png')
# dry cracked earth patch
es=np.load(R+'/earth_src.npy') if os.path.exists(R+'/earth_src.npy') else None
t=f32(base)
yy,xx=np.mgrid[0:64,0:64]; nz=periodic_noise(41,1.0)
blob=np.clip((1-np.sqrt(((xx-32)/19.0)**2+((yy-33)/14.0)**2))*2.2+nz*0.35,0,1)
if es is not None and es.ndim==3:
    e=es[100:164,100:164,:3].astype(np.float32)
    if e.max()<=1.01: e=e*255
else:
    e=np.ones((64,64,3),np.float32)*np.array([176,142,96],np.float32)
e=np.clip(e*np.array([1.08,0.98,0.84])+12,0,255)
crack=Image.new('L',(64,64),0); d=ImageDraw.Draw(crack); rng=np.random.default_rng(5)
for _ in range(7):
    x,y=32+rng.normal(0,7),33+rng.normal(0,5)
    pts=[(x,y)]
    for _ in range(4): x+=rng.normal(0,5); y+=rng.normal(0,4); pts.append((x,y))
    d.line(pts,fill=255,width=1)
cr=f32(crack)/255*blob
pa=(np.clip(blob*1.2,0,0.92))[...,None]
rgb=t[...,:3]*(1-pa)+e*pa
rgb=rgb*(1-0.55*cr[...,None])+np.array([0x2B,0x1A,0x12])*0.55*cr[...,None]
t2=np.dstack([rgb,t[...,3]]); w=interior_weight(64,edge=4,ramp=10)
Image.fromarray(np.clip(t2*w+f32(base)*(1-w),0,255).astype(np.uint8),'RGBA').save(R+'/cells_extra/grass_detail_1.png')
stamp_tile([('tuft_4',22,24,0.8),('tuft_0',40,30,0.7),('tuft_5',30,44,0.75)]).save(R+'/cells_extra/grass_detail_2.png')
stamp_tile([('pebbles_3',36,26,0.6),('tuft_1',24,40,0.7),('flowers_3',44,44,0.6)]).save(R+'/cells_extra/grass_detail_3.png')
print('decals',len(man),'detail 4')
