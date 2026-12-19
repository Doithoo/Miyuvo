"""Generate the original Miyuvo print series. Requires Pillow only for regeneration."""
from PIL import Image, ImageDraw, ImageChops, ImageFilter
from math import sin,cos,pi
from random import Random
from pathlib import Path

out = Path("Resources")
rng = Random(32)
def color(c):
    return bytes.fromhex(c)
def mix(a,b,f):
    return tuple(int(x+(y-x)*f) for x,y in zip(color(a),color(b)))
def sky(w,h,*colors):
    global im,d
    im=Image.new('RGB',(w,h))
    d=ImageDraw.Draw(im)
    for y in range(h):
        t=y*(len(colors)-1)/h
        k=int(t)
        d.line((0,y,w,y),mix(colors[k],colors[k+1],t-k))
def disc(x,y,r,c):
    d.ellipse((x-r,y-r,x+r,y+r),'#'+c)
def grain(size,name,amount=15):
    pic=im.resize(size,Image.Resampling.LANCZOS)
    noise=Image.effect_noise(size,amount).convert('RGB')
    ImageChops.add(pic,noise,offset=-128).save(out/(name+'.jpg'),quality=89,optimize=True)
def ridge(y,slope,c,amp,seed):
    w,h=im.size
    path=[]
    for x in range(w):
        t=x/w
        z=y+slope*t+amp*sum(sin(t*f+seed*f**.5)*a for f,a in [(7,1),(19,.34),(37,.16),(75,.09),(147,.044),(370,.022),(800,.01)])
        path.append((x,z+rng.random()*amp*.047))
    d.polygon([(0,h),*path,(w,h)],'#'+c)
    return path
def birds(x,y,n,scale=1):
    for i in range(n):
        a=x+rng.uniform(-150,150)*scale
        b=y+rng.uniform(-50,50)*scale
        r=rng.uniform(6,19)*scale
        d.polygon([(a-r,b-r*.33),(a-r*.5,b-r*.32),(a,b),(a+r*.5,b-r*.53),(a+r,b-r*.6),(a+r*.55,b-r*.42),(a,b+r*.22),(a-r*.5,b-r*.2)],'#23262d')
sky(3000,930,'af9c9a','ffa477','ffcf91','f6a878','df7061')
disc(2120,368,192,'fff1ba')
for i in range(100):
    x=rng.randint(0,3000)
    y=rng.randint(90,490)
    d.line((x,y,x+rng.randint(3,240),y),mix('ffc99b','ffe1ae',rng.random()),rng.randint(1,3))
ridge(475,12,'ed9172',1*44,12)
ridge(430,85,'ce6a58',58,5)
ridge(355,360,'874853',66,10)
ridge(720,-410,'92434a',78,23)
for y in range(555,930):
    d.line((0,y,3000,y),mix('ffbb80','91505b',(y-555)/375))
    for i in range(9):
        x=rng.gauss(2120,107+(y-555)*.18)
        d.line((x,y,x+rng.uniform(1,85),y),mix('ffac71','fff2ad',rng.random()),rng.randint(1,4))
for i in range(1500):
    x,y=rng.randint(0,3000),rng.randint(559,930)
    d.line((x,y,x+rng.randint(15,118),y),mix('894859','ffc387',rng.random()),rng.randint(1,2))
ridge(105,1090,'4d3b50',62,28)
ridge(2210,-1740,'533345',48,18)
ridge(180,1400,'27283a',65,14)
ridge(3200,-2620,'282635',34,17)
ridge(467,1280,'151c29',112,3)
birds(1750,238,8,1.32)
# Small sail on the inlet
d.polygon([(2301,655),(2347,655),(2338,663),(2310,663)],'#352838')
d.polygon([(2322,601),(2322,651),(2301,651)],'#fff1cf')
d.polygon([(2326,614),(2342,651),(2326,651)],'#472d38')
grain((2200,682),'sunset',10)
# Moss and fog
sky(950,950,'abcbbd','fff4c6','749a92')
disc(358,337,122,'fff9d3')
for j,c in enumerate(['94b4a2','62958b','407c73','215155','103039']):
    ridge(319+j*111,(-1)**j*118,c,78,8+j*1.2)
birds(601,231,6,.92)
grain((540,540),'mist')
# Jazz club
sky(950,950,'e87649','d34126')
for x,y in [(788,147),(643,535),(144,1000)]:
    disc(x,y,346,'1b1821')
    for k in range(110,345,7):
        d.arc((x-k,y-k,x+k,y+k),150,318,'#5b4946',2)
    disc(x,y,110,'ffbf6b')
    disc(x,y,13,'1b1821')
grain((540,540),'jazz')
# Poolside
sky(950,950,'2e75a0','8bd5da','ffe4bd')
d.rectangle((0,563,950,950),'#2489a1')
for i in range(500):
    x,y=rng.randint(0,950),rng.randint(565,950)
    d.line((x,y,x+rng.randint(3,92),y),mix('007399','a6e7da',rng.random()),rng.randint(1,4))
d.polygon([(0,0),(527,0),(527,650),(0,866)],'#f7ae7d')
d.polygon([(0,0),(435,0),(435,610),(0,747)],'#ffdeb1')
d.rectangle((0,0,230,435),'#af665c')
d.pieslice((-230,205,230,665),180,360,'#ffdeb1')
d.polygon([(0,732),(639,644),(895,710),(0,920)],'#ffedce')
d.polygon([(0,920),(895,710),(895,758),(0,950)],'#c36143')
disc(724,286,91,'fff4cf')
birds(724,444,4,.7)
grain((540,540),'pool')
# Midnight
sky(950,950,'0d122e','333f88','ba8eac')
for i in range(1200):
    disc(rng.randrange(950),rng.randrange(950),rng.choices([1,2,4],[85,13,2])[0],'fcecce')
disc(500,418,263,'ffcc88')
disc(455,388,263,'131a40')
for i in range(5):
    ridge(670+i*80,-95,['705d92','414180','293067','181f46','0a1032'][i],55,17*i)
grain((540,540),'moon',12)
# Piano
sky(950,950,'f8da92','fbb552')
for i in range(-4,13):
    x=i*127
    y=280+sin(i*.65)*133
    d.polygon([(x,y),(x+117,y+18),(x+362,y+571),(x+248,y+549)],'#fff0d3')
    if i%7 not in (2,6):
        d.polygon([(x+74,y-5),(x+134,y+4),(x+288,y+340),(x+224,y+329)],'#242737')
grain((540,540),'piano')
