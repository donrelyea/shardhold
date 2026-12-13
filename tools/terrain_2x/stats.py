#!/usr/bin/env python3
"""stats.py DIR... : luma stats + mean CIELAB b* (D65, + = yellow, - = blue) and a* for proof frames."""
import sys,numpy as np
from PIL import Image
def lab(a):
  c=a/255.0; l=np.where(c<=0.04045,c/12.92,((c+0.055)/1.055)**2.4)
  M=np.array([[0.4124,0.3576,0.1805],[0.2126,0.7152,0.0722],[0.0193,0.1192,0.9505]]); xyz=l@M.T/np.array([0.95047,1,1.08883])
  f=np.where(xyz>0.008856,np.cbrt(xyz),7.787*xyz+16/116); return 116*f[...,1]-16,500*(f[...,0]-f[...,1]),200*(f[...,1]-f[...,2])
def st(p):
  a=np.asarray(Image.open(p).convert('RGB')).astype(float); y=0.2126*a[...,0]+0.7152*a[...,1]+0.0722*a[...,2]; L,A,B=lab(a)
  return dict(mean=round(y.mean(),1),lt64=round((y<64).mean()*100,1),gt230=round((y>230).mean()*100,3),max=round(y.max(),1),b=round(B.mean(),2),a=round(A.mean(),2))
if __name__=='__main__':
  for d in sys.argv[1:]:
    for s in ['','_decals']:
      try: print(d,s or 'nodecals','full',st(f'{d}/proof_1280x720{s}.png'),'ground',st(f'{d}/proof_ground_only{s}.png'))
      except FileNotFoundError: pass
