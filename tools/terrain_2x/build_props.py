
from t2lib import *
OUT=R+'/cells'; cells=json.load(open(R+'/cells_meta_a.json'))
def save(name, im, **meta): im.save(f'{OUT}/{name}.png'); cells[name]=dict(meta,w=im.width,h=im.height)
def parts(path,minpx=900):
    rgba=key_cut(path); bx=label_parts(rgba,minpx); return [Image.fromarray(rgba[b[1]:b[3],b[0]:b[2]],'RGBA') for b in bx]
def shadowed(c, cx, cy, rx, ry, op=95):
    sh=Image.new('RGBA',c.size,(0,0,0,0)); ImageDraw.Draw(sh).ellipse([cx-rx,cy-ry,cx+rx,cy+ry],fill=(58,42,58,op))
    sh=sh.filter(ImageFilter.GaussianBlur(3)); sh.alpha_composite(c); return sh
def mute_gold(im, k=0.55):
    a=f32(im); rgb=a[...,:3]; g=rgb.mean(2,keepdims=True); olive=g*np.array([0.97,1.0,0.6])
    a[...,:3]=rgb*(1-k)+olive*k; return Image.fromarray(np.clip(a,0,255).astype(np.uint8),'RGBA')
def yel(im):
    a=f32(im); m=a[...,3]>128; return float((a[...,0][m]-a[...,1][m]).mean())
tr=parts(G+'/trees1.jpg'); print('trees',len(tr))
names=['tree_round_0','tree_round_1','tree_round_2','tree_round_3','tree_round_4','tree_small_0','tree_small_1','tree_big_0']
sizes=[(98,122),(96,120),(100,122),(96,120),(98,122),(74,96),(76,98),(110,124)]
for i,nm in enumerate(names):
    im=tr[i] if i<len(tr) else tr[i%len(tr)]
    if i==3: im=mute_gold(im,0.45)
    elif yel(im)>-8: im=mute_gold(im,0.75)
    c=place(im,112,128,56,127,*sizes[i])
    c=shadowed(c,64,121,30 if 'small' not in nm else 22,6)
    save(nm,c,anchor='bottom',pivot=[56,126])
cp=parts(G+'/canopy.jpg'); print('canopy',len(cp))
def yellowness(im):
    a=f32(im); m=a[...,3]>128; return (a[...,0][m]-a[...,2][m]).mean()-(a[...,1][m]-a[...,0][m]).mean()
cp=sorted(cp,key=yellowness)[:7]
for i in range(4):
    c=Image.new('RGBA',(112,128),(0,0,0,0))
    big=place(cp[i],112,128,56,127,112,104)
    l=place(cp[(i+3)%7],112,128,30,70,60,56); r_=place(cp[(i+5)%7],112,128,84,64,60,56)
    c.alpha_composite(l); c.alpha_composite(r_); c.alpha_composite(big)
    save(f'canopy_fill_{i}',c,anchor='bottom',pivot=[56,126])
rk=parts(G+'/rocks.jpg',minpx=400); print('rocks',len(rk))
save('stump',shadowed(place(rk[0],64,64,32,61,44,40),36,58,18,4),anchor='bottom',pivot=[32,60])
bsz=[(58,70),(50,60),(46,52),(40,46),(60,80),(48,58),(30,30)]
bl=rk[1:8]
for i in range(6):
    c=place(bl[i],64,96,32,90,*bsz[i]); c=shadowed(c,36,86,bsz[i][0]*0.45,6)
    save(f'boulder_loose_{i}',c,anchor='bottom',pivot=[32,88])
for nm in ['gold_mine','quarry']:
    rgba=key_cut(G+f'/{nm}.jpg'); im=tight(Image.fromarray(rgba,'RGBA'))
    c=place(im,160,184,80,180,156,176)
    save(nm,c,anchor='bottom',pivot=[80,172])
pl=prep_tex(G+'/planks.jpg',256,hp=20,k=0.9); Image.fromarray(np.clip(periodic_tile(pl,20,20),0,255).astype(np.uint8)).save(OUT+'/bridge.png'); cells['bridge']=dict(anchor='top',w=64,h=64)
json.dump(cells,open(R+'/cells_meta.json','w')); print('ok',len(cells))
