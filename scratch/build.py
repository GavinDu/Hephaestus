import json,os,urllib.request
from PIL import Image
import numpy as np
os.chdir(os.path.dirname(os.path.abspath(__file__)))
for s in json.load(open('samples.json')):
    f='/tmp/'+s['u'].replace('/','_')
    if not os.path.exists(f): urllib.request.urlretrieve('https://raw.githubusercontent.com/'+s['u'],f)
    im=Image.open(f).convert('RGB'); w,h=im.size; c=s['c']; r=lambda v:int(v+.5)
    x,y=r(c[0]*w),r(c[1]*h); im=im.crop((x,y,x+r((c[2]-c[0])*w),y+r((c[3]-c[1])*h)))
    im.save(f"sets/{s['n']}.jpg",quality=92)
    if not os.path.exists(f"masks/{s['n']}.png"): continue
    m=Image.open(f"masks/{s['n']}.png").convert('L').resize(im.size); a=np.asarray(m)
    ys,xs=np.where(a>127); pad=.06*max(xs.max()-xs.min(),ys.max()-ys.min())
    box=(max(0,int(xs.min()-pad)),max(0,int(ys.min()-pad)),min(im.width,int(np.ceil(xs.max()+1+pad))),min(im.height,int(np.ceil(ys.max()+1+pad))))
    o=im.convert('RGBA'); o.putalpha(m); o=o.crop(box); k=512/max(o.size)
    if k<1:o=o.resize((round(o.width*k),round(o.height*k)))
    o.save(f"sets/{s['n']}.cut.png")
