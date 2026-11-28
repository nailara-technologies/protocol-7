# nailara : spokes = the main ring itself [ owner 2026-11-28 ] -- score 0.692 with 2
# parameters fewer than the free fit [ 0.703 ] ; found : spoke ring centre ~1.29 x ring
# radius, sideways push ~0.9 px [ ~0 ], mask ~1.613 x ring radius [ phi 1.618 ? ]
import math, random
import numpy as np
from PIL import Image
ref=Image.open('/data/projects/protocol-7/data/gfx/logos/nailara.png').convert('RGBA')
bg=Image.new('RGBA',ref.size,(0,0,0,255)); bg.alpha_composite(ref)
L=np.asarray(bg.convert('L'),dtype=float)
# white outline pixels only [ the glow is blue, the lines near white ]
rgb=np.asarray(bg.convert('RGB'),dtype=float)
target=(rgb.min(axis=2)>150)
ys,xs=np.mgrid[0:128,0:128]; X=xs+0.5-64; Y=ys+0.5-64
R=np.hypot(X,Y); TH=np.arctan2(X,-Y)  # 0 = up, clockwise
def rot(X,Y,deg):
    a=math.radians(deg); c,s=math.cos(a),math.sin(a); return X*c-Y*s, X*s+Y*c
def solid(X,Y,p,e):
    p=dict(p); p['rc']=p['band_out']; p['aw']=p['band_out']-p['band_in']
    R=np.hypot(X,Y)
    out=(R>=p['band_in']+e)&(R<=p['band_out']-e)
    ann=(R>=p['band_out']-1+e)&(R<=p['R_out']-e)
    for i in range(8):
        x,y=rot(X,Y,-i*45)
        # two circles pushed into each other ; their union's outline band
        d1=np.hypot(x-p['dx'],y-p['cy']); d2=np.hypot(x+p['dx'],y-p['cy'])
        U=(d1<=p['rc']-e)|(d2<=p['rc']-e)
        I=(d1<=p['rc']-p['aw']+e)|(d2<=p['rc']-p['aw']+e)
        out|=ann&U&~I
    return out
def module(X,Y,p): return solid(X,Y,p,0)&~solid(X,Y,p,p['w'])
def logo(p):
    m=module(X,Y,p); x,y=rot(X,Y,-p['sr']); return m|module(x/p['sc'],y/p['sc'],p)
def score(p):
    m=logo(p); inter=(m&target).sum(); return inter/((m|target).sum()+1e-9)
base=dict(band_in=21.8,band_out=29.6,R_out=47.7,dx=8,cy=-42,w=1.9,sc=0.41,sr=22.5)
rng={'band_in':(20,24),'band_out':(27,31),'R_out':(39,48),'dx':(0,20),'cy':(-60,-25),'w':(1.4,2.4),'sc':(0.40,0.45),'sr':(22.5,22.5)}
best=dict(base); bs=score(best); random.seed(7)
for it in range(2500):
    p=dict(best); k=random.choice(list(rng)); lo,hi=rng[k]
    step=(hi-lo)*(0.25 if it<800 else 0.06)
    p[k]=min(hi,max(lo,p[k]+random.uniform(-step,step)))
    s=score(p)
    if s>bs: best,bs=p,s
print(round(bs,3),{k:round(v,2) for k,v in best.items()})
m=logo(best)
out=np.asarray(bg.convert('RGB')).copy(); out[m]=[255,90,40]
Image.fromarray(out).resize((512,512),Image.NEAREST).save('yfit3.png')
