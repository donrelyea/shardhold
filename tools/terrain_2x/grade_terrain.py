
#!/usr/bin/env python3
"""Repeatable global grade for Shardhold 2x Ochre Steppe terrain (and building copies).
v1-v3: L' = L + lift*L^curve in linear light (soft knee above 0.80, no clipping), chroma scaled at constant hue/value.
v4 adds: toe   - deepens pixels that were dark in the ungraded art (ink, doorways, crevices, shadow sides):
                 factor = 1 - toe*(1-Y0/pivot)^2 for Y0<pivot (Y0 = ungraded sRGB luma 0-1)
         olive - pulls lemon yellow-greens (hue 45-85 deg, weighted by saturation*value) back toward olive-khaki
         local - (sprites only) alpha-aware luminance unsharp mask, radius 'radius', for building local contrast
         cap   - soft ceiling on output luma (sRGB 0-255) so fx keep the top of the range
"""
import argparse, os, json, sys
import numpy as np
from PIL import Image, ImageFilter
HERE=os.path.dirname(os.path.abspath(__file__))
SKIP={'gold_mine.png','quarry.png'}
def srgb2lin(c): return np.where(c<=0.04045, c/12.92, ((c+0.055)/1.055)**2.4)
def lin2srgb(c): return np.where(c<=0.0031308, c*12.92, 1.055*np.power(np.maximum(c,0),1/2.4)-0.055)
def luma(rgb): return 0.2126*rgb[...,0]+0.7152*rgb[...,1]+0.0722*rgb[...,2]
def grade(im, lift, curve, sat, wlift=None, knee=0.80, toe=0.0, pivot=0.35, olive=0.0, local=0.0, radius=3.0, cap=None, ohue=0.0, cool=0.0):
    a=np.asarray(im.convert('RGBA')).astype(np.float64)/255
    rgb=a[...,:3]; lin=srgb2lin(rgb); Y0=luma(rgb)
    L=srgb2lin(Y0)
    lf=lift if wlift is None else wlift
    Lt=L+lf*np.power(L,curve)
    over=Lt>knee; Lt=np.where(over, knee+(1-knee)*(1-np.exp(-(Lt-knee)/(1-knee))), Lt)
    out=lin2srgb(np.clip(lin*(Lt/np.maximum(L,1e-5))[...,None],0,1))
    if toe:
        t=np.clip(1-Y0/pivot,0,1); fac=1-toe*t*t; out=out*fac[...,None]
    if sat or olive or ohue:
        v=out.max(2); mn=out.min(2); c=v-mn; s=np.where(v>0,c/np.maximum(v,1e-6),0)
        r,g,b=out[...,0],out[...,1],out[...,2]
        h=np.where(v==r,((g-b)/np.maximum(c,1e-6))%6,np.where(v==g,(b-r)/np.maximum(c,1e-6)+2,(r-g)/np.maximum(c,1e-6)+4))*60
        Ypre=luma(out)
        k=np.full(s.shape,1+sat); h2=h
        if olive or ohue:
            # v4c: band centred on 56 deg (ochre-olive grass + lemon greens); roads (~37) and dirt (~35) are barely touched
            w=np.clip(1-np.abs(h-56)/20,0,1)*np.clip((s-0.25)/0.3,0,1)*np.clip((v-0.45)/0.3,0,1)
            k=k*(1-olive*w); h2=h+ohue*w
            out=out*(1-0.04*olive*w)[...,None]; v=out.max(2)
        s2=np.clip(s*k,0,1)
        # HSV -> RGB with new hue/sat, same value
        hh=(h2%360)/60; i=np.floor(hh).astype(int)%6; f=hh-np.floor(hh)
        p=v*(1-s2); q=v*(1-s2*f); t_=v*(1-s2*(1-f))
        cols=[(v,t_,p),(q,v,p),(p,v,t_),(p,q,v),(t_,p,v),(v,p,q)]
        o2=np.zeros_like(out)
        for n_,(cr,cg,cb) in enumerate(cols):
            m_=(i==n_); o2[...,0]=np.where(m_,cr,o2[...,0]); o2[...,1]=np.where(m_,cg,o2[...,1]); o2[...,2]=np.where(m_,cb,o2[...,2])
        if ohue: o2=o2*(Ypre/np.maximum(luma(o2),1e-4))[...,None]   # hue shift must not change brightness
        out=np.clip(o2,0,1)
    if cool:
        # v4c global yellow-cast control (ONE parameter): white-point shift toward cooler/bluer in linear light,
        # per-pixel luma preserved so brightness targets hold. 0 = off, ~0.06 = gentle, 0.12 = strong.
        lo=srgb2lin(np.clip(out,0,1)); Yb=luma(out)
        lo=lo*np.array([1-0.5*cool,1-0.5*cool,1+1.2*cool])
        o3=lin2srgb(np.clip(lo,0,1)); o3=o3*(Yb/np.maximum(luma(o3),1e-4))[...,None]; out=np.clip(o3,0,1)
    if local:
        al=a[...,3:4]; Yc=luma(out)[...,None]*al
        bl=np.asarray(Image.fromarray(np.uint8(np.clip(Yc[...,0],0,1)*255)).filter(ImageFilter.GaussianBlur(radius))).astype(np.float64)/255
        ba=np.asarray(Image.fromarray(np.uint8(al[...,0]*255)).filter(ImageFilter.GaussianBlur(radius))).astype(np.float64)/255
        Yb=np.where(ba>1e-3,bl/np.maximum(ba,1e-3),Yc[...,0])
        Y=luma(out); Yn=np.clip(Y+local*(Y-Yb),0,1)
        out=out*(Yn/np.maximum(Y,1e-4))[...,None]
    if cap:
        Y=luma(out)*255; c0=cap-14
        Yn=np.where(Y>c0, c0+14*np.tanh((Y-c0)/14), Y)
        out=out*(Yn/np.maximum(Y,1e-4))[...,None]
    res=np.dstack([np.clip(out,0,1),a[...,3]])
    return Image.fromarray(np.round(res*255).astype(np.uint8),'RGBA')
def road_adjust(im, dark=0.06, contrast=0.35, warm=0.05, mid=0.66, fold=0.0):
    """v4c road/dirt tweak on an already-graded cell: gentle midtone S-curve around 'mid' luma (sRGB 0-1) for more value
    variation, slightly deeper overall, warmer sand. Per-pixel, so tiles stay seamless."""
    a=np.asarray(im.convert('RGBA')).astype(np.float64)/255; rgb=a[...,:3]; Y=luma(rgb)
    x=(Y-mid)
    Yn=mid+x*(1+contrast)*(1-0.5*np.clip(np.abs(x)/0.3,0,1)*contrast/(1+contrast))   # S-curve: stretch near mid, ease at extremes
    Yn=Yn*(1-dark)
    out=rgb*(Yn/np.maximum(Y,1e-4))[...,None]
    out=out*np.array([1+warm,1.0,1-warm*1.7])
    # keep luma where the warm tint moved it
    out=out*(Yn/np.maximum(luma(out),1e-4))[...,None]
    return Image.fromarray(np.round(np.dstack([np.clip(out,0,1),a[...,3]])*255).astype(np.uint8),'RGBA')
ROADLIKE=('road_','dirt')
def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--out',required=True); ap.add_argument('--lift',type=float,required=True)
    ap.add_argument('--curve',type=float,default=0.5); ap.add_argument('--sat',type=float,required=True)
    ap.add_argument('--water-lift',type=float,default=None); ap.add_argument('--src',default='cells,cells_extra')
    ap.add_argument('--toe',type=float,default=0); ap.add_argument('--pivot',type=float,default=0.35)
    ap.add_argument('--olive',type=float,default=0); ap.add_argument('--ohue',type=float,default=0); ap.add_argument('--cool',type=float,default=0)
    for k_,d_ in [('road_dark',0),('road_contrast',0),('road_warm',0),('road_mid',0.66)]: ap.add_argument('--'+k_.replace('_','-'),type=float,default=d_)
    ap.add_argument('--cap',type=float,default=None)
    o=ap.parse_args()
    dst=os.path.join(HERE,o.out); os.makedirs(dst+'/cells',exist_ok=True)
    kw=dict(toe=o.toe,pivot=o.pivot,olive=o.olive,cap=o.cap,ohue=o.ohue,cool=o.cool)
    n=0
    for sd in o.src.split(','):
        src=os.path.join(HERE,sd)
        if not os.path.isdir(src): continue
        for f in sorted(os.listdir(src)):
            if not f.endswith('.png'): continue
            im=Image.open(os.path.join(src,f))
            if f in SKIP: im.convert('RGBA').save(f'{dst}/cells/{f}'); continue
            wl=o.water_lift if f.startswith('water_') else None
            gi=grade(im,o.lift,o.curve,o.sat,wl,**kw)
            if f.startswith(ROADLIKE) and (o.road_dark or o.road_contrast or o.road_warm): gi=road_adjust(gi,o.road_dark,o.road_contrast,o.road_warm,o.road_mid)
            gi.save(f'{dst}/cells/{f}'); n+=1
    json.dump(dict(vars(o),skip=sorted(SKIP)),open(f'{dst}/grade_params.json','w'),indent=2)
    print('graded',n,'->',dst)
if __name__=='__main__': main()
