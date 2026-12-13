
import numpy as np, json, os, colorsys
from PIL import Image, ImageFilter, ImageDraw
from collections import deque
R='/workspace/shardhold-art/terrain_2x/round2'; G=R+'/gen'; G1='/workspace/shardhold-art/terrain_2x/round1/gen'
T=64
def f32(im): return np.asarray(im).astype(np.float32)
def periodic_noise(seed, amp, n=64, terms=6, maxf=4):
    r=np.random.default_rng(seed); y,x=np.mgrid[0:n,0:n]+0.5; out=np.zeros((n,n))
    for _ in range(terms):
        fx,fy=r.integers(-maxf,maxf+1,2)
        if fx==0 and fy==0: fx=1
        ph=r.random()*6.283; a=1/np.hypot(fx,fy)
        out+=a*np.sin(6.283*(fx*x+fy*y)/n+ph)
    return out/np.abs(out).max()*amp
def highpass(a, rad=10, k=0.85):
    im=Image.fromarray(np.clip(a,0,255).astype(np.uint8)); bl=f32(im.filter(ImageFilter.GaussianBlur(rad)))
    mean=a.reshape(-1,3).mean(0); return mean+(a-bl)*k
def periodic_tile(src, x0, y0, n=64):
    a=src[y0:y0+n,x0:x0+n]
    t=np.linspace(0,1,n,endpoint=False)+0.5/n; w1=np.clip(np.minimum(t,1-t)*2*1.7,0,1); w=np.outer(w1,w1)[...,None]
    r=np.roll(np.roll(a,n//2,0),n//2,1); return a*w+r*(1-w)
def interior_weight(n=64, edge=5, ramp=14):
    t=np.arange(n)+0.5; d=np.minimum(t,n-t); w1=np.clip((d-edge)/ramp,0,1); return np.minimum.outer(w1,w1)[...,None]
def prep_tex(path, size, hp=10, k=0.85, tint=None):
    im=Image.open(path).convert('RGB').resize((size,size),Image.LANCZOS); a=f32(im)
    a=highpass(a,hp,k)
    if tint is not None: a=a*np.array(tint)
    return a
def key_cut(path, thr=70, erode=1):
    a=f32(Image.open(path).convert('RGB'))
    bg=np.median(np.concatenate([a[:10].reshape(-1,3),a[-10:].reshape(-1,3),a[:,:10].reshape(-1,3),a[:,-10:].reshape(-1,3)]),0)
    d=np.sqrt(((a-bg)**2).sum(2))
    alpha=np.clip((d-thr*0.5)/(thr*0.9),0,1)
    al=Image.fromarray((alpha*255).astype(np.uint8))
    if erode: al=al.filter(ImageFilter.MinFilter(3))
    alpha=f32(al)/255
    am=np.maximum(alpha,0.05)[...,None]
    fg=(a-(1-am)*bg)/am
    g=fg[...,1]; spill=np.minimum(fg[...,0],fg[...,2])-g
    fix=np.clip(spill,0,None)[...,None]*np.array([1,0,1])
    fg=np.clip(fg-fix*0.9,0,255)
    return np.dstack([fg,alpha*255]).astype(np.uint8)
def label_parts(rgba, minpx=900, s=3):
    al=rgba[...,3]>100; small=al[::s,::s]; sh,sw=small.shape; lab=np.zeros((sh,sw),np.int32); boxes=[]; cur=0
    for y in range(sh):
        for x in range(sw):
            if small[y,x] and not lab[y,x]:
                cur+=1; q=deque([(y,x)]); lab[y,x]=cur; ys=[];xs=[]
                while q:
                    cy,cx=q.popleft(); ys.append(cy); xs.append(cx)
                    for dy in(-1,0,1):
                        for dx in(-1,0,1):
                            ny,nx=cy+dy,cx+dx
                            if 0<=ny<sh and 0<=nx<sw and small[ny,nx] and not lab[ny,nx]:
                                lab[ny,nx]=cur; q.append((ny,nx))
                if len(ys)*s*s>=minpx: boxes.append((max(min(xs)*s-3,0),max(min(ys)*s-3,0),min(max(xs)*s+s+3,rgba.shape[1]),min(max(ys)*s+s+3,rgba.shape[0])))
    if not boxes: return []
    cy=np.array([(b[1]+b[3])/2 for b in boxes]); hgt=np.median([b[3]-b[1] for b in boxes])
    rows=np.round((cy-cy.min())/(hgt*0.8)).astype(int)
    order=sorted(range(len(boxes)),key=lambda i:(rows[i],boxes[i][0]))
    return [boxes[i] for i in order]
def tight(img):
    bb=img.getchannel('A').point(lambda v:255 if v>8 else 0).getbbox(); return img.crop(bb)
def place(img, cw, ch, px, py, maxw, maxh, cx=None):
    img=tight(img); r=min(maxw/img.width, maxh/img.height); img=img.resize((max(1,round(img.width*r)),max(1,round(img.height*r))),Image.LANCZOS)
    c=Image.new('RGBA',(cw,ch),(0,0,0,0)); c.alpha_composite(img,(int(round((cx if cx is not None else px)-img.width/2)), py-img.height)); return c
def masks47():
    out=[]
    for m in range(256):
        n,e,s,w=m&1,m&2,m&4,m&8
        if (m&16) and not(n and e): continue
        if (m&32) and not(e and s): continue
        if (m&64) and not(s and w): continue
        if (m&128) and not(w and n): continue
        out.append(m)
    return out
def blob_field(mask, d, rout, rin, n=64):
    y,x=np.mgrid[0:n,0:n]+0.5; s=np.zeros((n,n))
    N,E,S,W=bool(mask&1),bool(mask&2),bool(mask&4),bool(mask&8)
    quads=[(x<n/2)&(y<n/2),(x>=n/2)&(y<n/2),(x>=n/2)&(y>=n/2),(x<n/2)&(y>=n/2)]
    spec=[(N,W,bool(mask&128),y,x),(N,E,bool(mask&16),y,n-x),(S,E,bool(mask&32),n-y,n-x),(S,W,bool(mask&64),n-y,x)]
    for q,(cv,ch,dg,a,b) in zip(quads,spec):
        if cv and ch and dg: v=np.full((n,n),99.0)
        elif cv and not ch: v=b-d
        elif ch and not cv: v=a-d
        elif not cv and not ch:
            c=d+rout; inr=(a<c)&(b<c); v=np.where(inr, rout-np.hypot(a-c,b-c), np.minimum(a-d,b-d))
        else:
            c=d-rin; inr=(a>c)&(b>c); v=np.where(inr, np.hypot(a-c,b-c)-rin, np.maximum(a-d,b-d))
        s=np.where(q,v,s)
    return s
def grad_light(s):
    gy,gx=np.gradient(s); g=np.hypot(gx,gy)+1e-6
    return (gx+gy)/(g*1.4142)
def vis_hash(x,y):
    M=(1<<64)
    def wrap(v):
        v%=M; return v-M if v>=(1<<63) else v
    n=wrap(x*374761393+y*668265263); n=wrap((n^(n>>13))*1274126177); return abs(n)
