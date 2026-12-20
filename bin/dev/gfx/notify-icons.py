#!/usr/bin/env python3
## notification icons in the blue-doc palette : writes data/gfx/icons/notify/*.png ##
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import math, subprocess
import os
S=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','..','data','gfx','icons','notify','')
N=512; BG=(9,5,42); FG=(6,71,195)
def font(name,s): return ImageFont.truetype(subprocess.run(['fc-match','-f','%{file}',name],capture_output=True,text=True).stdout,s)
def medal(glyph, hue, rim):
    im=Image.new('RGBA',(N,N),(0,0,0,0)); d=ImageDraw.Draw(im)
    c=N//2; r=int(N*.46)
    # vortex-ish body : concentric rings slightly darker inward
    for k in range(40,0,-1):
        t=k/40; rr=int(r*t)
        col=tuple(int(BG[i]*(1-.35*t)+rim[i]*.18*t) for i in range(3))
        d.ellipse((c-rr,c-rr,c+rr,c+rr),fill=col+(255,))
    d.ellipse((c-r,c-r,c+r,c+r),outline=rim+(255,),width=int(N*.025))
    g=Image.new('L',(N,N),0); gd=ImageDraw.Draw(g); glyph(gd,c)
    glow=g.filter(ImageFilter.GaussianBlur(N*.035))
    layer=Image.new('RGBA',(N,N),hue+(0,)); layer.putalpha(glow.point(lambda v:min(255,int(v*1.4))))
    im=Image.alpha_composite(im,layer)
    core=Image.new('RGBA',(N,N),tuple(min(255,int(h*1.35+30)) for h in hue)+(0,)); core.putalpha(g)
    return Image.alpha_composite(im,core)
def g_info(d,c):
    w=int(N*.075); d.ellipse((c-w*1.1,c-N*.25,c+w*1.1,c-N*.25+w*2.2),fill=255)
    d.rounded_rectangle((c-w,c-N*.09,c+w,c+N*.25),radius=w//2,fill=255)
def g_warn(d,c):
    h=N*.5; pts=[(c,c-h*.55),(c+h*.58,c+h*.45),(c-h*.58,c+h*.45)]
    d.polygon(pts,outline=255,width=int(N*.035)); w=int(N*.035)
    d.rounded_rectangle((c-w,c-h*.22,c+w,c+h*.16),radius=w//2,fill=255); d.ellipse((c-w*1.1,c+h*.24,c+w*1.1,c+h*.24+w*2.2),fill=255)
def g_reload(d,c):
    r=N*.22; w=int(N*.06); d.arc((c-r,c-r,c+r,c+r),start=-60,end=250,fill=255,width=w)
    a=math.radians(-60); x,y=c+r*math.cos(a),c+r*math.sin(a); s=N*.09
    d.polygon([(x+s*1.1,y-s*.1),(x-s*.6,y-s*.9),(x-s*.3,y+s*.9)],fill=255)
def g_cue(d,c):
    for k,rr in enumerate((.08,.16,.24)):
        r=N*rr; d.arc((c-r-N*.06,c-r,c+r-N*.06,c+r),start=-50,end=50,fill=255,width=int(N*.04))
    d.ellipse((c-N*.12,c-N*.04,c-N*.04,c+N*.04),fill=255)
def g_dnd(d,c):
    r=N*.22; d.ellipse((c-r,c-r,c+r,c+r),outline=255,width=int(N*.05)); w=int(N*.045)
    d.rounded_rectangle((c-r*.62,c-w,c+r*.62,c+w),radius=w//2,fill=255)
amber=(230,140,20); blue=FG; violet=(110,60,230)
set_=[('info',g_info,blue,(40,30,140)),('warn',g_warn,amber,(120,60,20)),('reload',g_reload,(30,150,200),(20,60,120)),('cue',g_cue,violet,(60,30,140)),('dnd',g_dnd,(200,40,90),(90,20,60))]
tiles=[]
for name,g,h,rim in set_:
    m=medal(g,h,rim); m.resize((256,256),Image.LANCZOS).save(S+'%s.png'%name)

#,,..,,,.,.,.,,.,,.,,,,.,,,..,.,,,,,.,...,,,,,..,,...,...,,..,.,,,.,.,..,,..,,
#UOZKXTUQRXMSENFERVQQITUZCY3SYXBGODE4AF6U3SO45BLLA6O4NVYO2WJ7SLE5ZY6KP6PF42JS2
#\\\|TU32UTAXNOP4QCZWYOV3UJZMSP7QCJGXR5WHTPQJA62Z5DBHRVI \ / AMOS7 \ YOURUM ::
#\[7]JR2WDR5FSTLXKXLRV2EQ26D3JHH2S2ICAGJ44DFBMLQCZJEKXQDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
