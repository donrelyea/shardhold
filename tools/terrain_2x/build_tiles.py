
from t2lib import *
OUT=R+'/cells'; os.makedirs(OUT,exist_ok=True)
cells={}
def save(name, arr_or_img, **meta):
    im=arr_or_img if isinstance(arr_or_img,Image.Image) else Image.fromarray(np.clip(arr_or_img,0,255).astype(np.uint8))
    im.save(f'{OUT}/{name}.png'); cells[name]=dict(meta, w=im.width, h=im.height)
grass_src=prep_tex(G1+'/grass_B.jpg',448,hp=9,k=0.8,tint=[1.0,1.0,0.96])
earth_src=prep_tex(G1+'/earth_B.jpg',384,hp=9,k=0.75)
water_src=prep_tex(G1+'/water_B.jpg',448,hp=14,k=0.9)
rock_src=prep_tex(G+'/rock_tex.jpg',320,hp=30,k=1.0)
grass_base=periodic_tile(grass_src,40,60)
iw=interior_weight()
offs=[(40,60),(200,30),(300,250),(90,320),(260,140)]
for i,(ox,oy) in enumerate(offs):
    v=grass_src[oy:oy+64,ox:ox+64]
    yy,xx=np.mgrid[0:64,0:64]+0.5; rad=np.clip(1-np.hypot(xx-32,yy-32)/30,0,1)[...,None]**1.5
    if i==3: v=v*(1+rad*np.array([0.025,0.012,-0.03]))
    if i==4: v=v*(1-rad*0.025)
    g=grass_base*(1-iw)+v*iw if i else grass_base
    save(f'grass_{i}',g,anchor='top')
wbase=periodic_tile(water_src,50,50)
for i,(ox,oy) in enumerate([(50,50),(220,90),(120,280),(300,300)]):
    v=water_src[oy:oy+64,ox:ox+64]; save(f'water_{i}', wbase*(1-iw)+v*iw if i else wbase, anchor='top')
road_tex=periodic_tile(earth_src,60,60)*np.array([1.22,1.17,1.06])
dirt_tex=periodic_tile(earth_src,200,200)*np.array([0.97,0.9,0.8])
bank_tex=periodic_tile(earth_src,120,240)*np.array([1.08,1.0,0.84])
rock_base=periodic_tile(rock_src,30,30)
np.save(R+'/grass_src.npy',grass_src); np.save(R+'/earth_src.npy',earth_src)
y,x=np.mgrid[0:64,0:64]+0.5; nz=periodic_noise(3,9,terms=8,maxf=5)
rr=np.hypot((x-32)*1.15,(y-33)*0.95)+nz; a=np.clip((24-rr)/12,0,1)*0.72
save('dirt',np.dstack([dirt_tex,a*255]),anchor='top')
NZ1=periodic_noise(11,4.5); NZ2=periodic_noise(12,2.0,maxf=8,terms=8); NZ=NZ1+NZ2
def shore_tile(m):
    s=blob_field(m,15,17,15)+NZ
    land=np.clip(0.5-s/1.2,0,1)
    sandw=np.clip((s+9)/9,0,1)*land
    rgb=grass_base*(1-sandw[...,None])+bank_tex*sandw[...,None]
    wet=np.clip(1-np.abs(s+1.0)/2.2,0,1)*land; rgb=rgb*(1-0.25*wet[...,None])
    al=land.copy()
    wside=np.clip(s,0,None)
    shallow=np.clip(1-wside/10,0,1)*(1-land)
    shadow=np.clip(1-wside/7,0,1)*(1-land)*np.clip(-grad_light(s)*-1,0,1)
    col_sh=np.array([150,160,140]); col_dk=np.array([40,48,50])
    wrgb=(col_sh*shallow[...,None]*0.5+col_dk*shadow[...,None])/np.maximum(shallow*0.5+shadow,1e-3)[...,None]
    wal=np.clip(shallow*0.28+shadow*0.4,0,0.6)
    rgb=rgb*al[...,None]+wrgb*(1-al[...,None]); al=al+wal*(1-al)
    return np.dstack([rgb,al*255])
def road_tile(m):
    s=blob_field(m,13,17,13)+NZ*0.8
    a=np.clip(0.5+s/1.2,0,1)
    L=grad_light(s)
    rim=np.clip(1-s/6,0,1)*a
    rgb=road_tex*(1-0.22*rim[...,None]*np.clip(L,0,1)[...,None])+np.array([20,16,8])*rim[...,None]*np.clip(-L,0,1)[...,None]*0.6
    fr=np.clip(1-np.abs(s+2)/3,0,1)*(1-a)
    rgb=rgb*(1-fr[...,None])+dirt_tex*0.8*fr[...,None]; a=a+fr*0.55
    return np.dstack([rgb,a*255])
rock_vars={'':(30,30),'_b':(150,40),'_c':(60,170),'_d':(180,190)}
def rock_tile(m, var=''):
    s=blob_field(m,10,20,8)+NZ*1.2
    a=np.clip(0.5+s/1.5,0,1)
    ox,oy=rock_vars[var]; tex=rock_base*(1-iw)+rock_src[oy:oy+64,ox:ox+64]*iw if var else rock_base
    soil=np.clip(1-s/5,0,1)*a
    rgb=tex*(1-soil[...,None]*0.6)+np.array([96,72,44])*soil[...,None]*0.6
    fr=np.clip(1-np.abs(s+3)/4,0,1)*(1-a); rgb=rgb*(1-fr[...,None])+dirt_tex*0.75*fr[...,None]; a=a+fr*0.6
    sh=np.clip(1-np.abs(s+5)/5,0,1)*(1-a)*np.clip(-grad_light(s),0,1)
    rgb=rgb*(1-sh[...,None])+np.array([58,42,58])*sh[...,None]; a=a+sh*0.35
    return np.dstack([rgb,a*255])
for m in masks47():
    save(f'shore_{m:03d}',shore_tile(m),anchor='top'); save(f'road_{m:03d}',road_tile(m),anchor='top'); save(f'rock_{m:03d}',rock_tile(m),anchor='top')
for v in ['_b','_c','_d']: save(f'rock_255{v}',rock_tile(255,v),anchor='top')
def fillet(corner, d=13, rf=46):
    n=128; y,x=np.mgrid[0:n,0:n]+0.5; u=x-64; v=y-64
    fx=corner[1]=='w'; fy=corner[0]=='s'
    uu=-u if fx else u; vv=-v if fy else v
    nz=np.tile(NZ*0.8,(2,2))
    c=(d-rf,-d+rf); dist=np.hypot(uu-c[0],vv-c[1])
    inbox=(uu>d-rf)&(uu<d+4)&(vv<-d+rf)&(vv>-d-4)
    s=np.where(inbox,dist-rf,-50)+nz
    a=np.clip(0.5+s/1.2,0,1)*inbox
    rt=np.tile(road_tex,(2,2,1)); rim=np.clip(1-s/6,0,1)*a
    rgb=rt*(1-0.18*rim[...,None])
    return np.dstack([rgb,a*255])
for c in ['ne','nw','se','sw']: save(f'road_fillet_{c}',fillet(c),anchor='centre_on_tile_corner')
def bridge_piece(side):
    base=blob_field(2|8,13,17,10)+NZ*0.8
    y,x=np.mgrid[0:64,0:64]+0.5
    flare=np.clip((x-20)/30,0,1)
    s=base+flare*20
    a=np.clip(0.5+s/1.2,0,1); rgb=road_tex.copy()
    img=Image.fromarray(np.dstack([rgb,a*255]).astype(np.uint8),'RGBA'); dr=ImageDraw.Draw(img)
    # v4c: round turned-wood abutment posts (light top-left, ink rim, soft cast shadow bottom-right) instead of boxes
    S=4; lay=Image.new('RGBA',(64*S,64*S),(0,0,0,0)); ld=ImageDraw.Draw(lay)
    for cy_ in ():
        cx_=56; r_=6.6
        ld.ellipse([(cx_+1.8-r_)*S,(cy_+2.2-r_)*S,(cx_+1.8+r_)*S,(cy_+2.2+r_)*S],fill=(40,26,20,110))
    lay=lay.filter(ImageFilter.GaussianBlur(1.4*S/2))
    ld=ImageDraw.Draw(lay)
    for cy_ in ():
        cx_=56; r_=6.6
        ld.ellipse([(cx_-r_)*S,(cy_-r_)*S,(cx_+r_)*S,(cy_+r_)*S],fill=(43,26,18,255))
        for k_ in range(8):
            f_=k_/8; rr=(r_-1.0)*(1-0.5*f_*0)  # concentric shading discs, lit centre pushed to the top-left
            col=tuple(int(c0+(c1-c0)*f_) for c0,c1 in zip((70,56,44),(132,114,96)))
            rr=(r_-1.1)*(1-f_*0.72); ox=-2.0*f_; oy=-2.0*f_
            ld.ellipse([(cx_+ox-rr)*S,(cy_+oy-rr)*S,(cx_+ox+rr)*S,(cy_+oy+rr)*S],fill=col+(255,))
    lay=lay.resize((64,64),Image.LANCZOS); img.alpha_composite(lay)
    rot={'e':0,'n':90,'w':180,'s':270}[side]
    return img.rotate(rot)
for sd in 'nesw': save(f'road_bridge_{sd}',bridge_piece(sd),anchor='top')
json.dump(cells,open(R+'/cells_meta_a.json','w'))
print('ok',len(cells))
