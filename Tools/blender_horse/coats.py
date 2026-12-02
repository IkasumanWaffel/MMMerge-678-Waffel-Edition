import numpy as np, sys
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree
P=np.load('pos.npy'); N=np.load('nrm.npy'); M=np.load('mask.npy')
W=P.shape[0]
x,y,z=P[...,0],P[...,1],P[...,2]
rng=np.random.default_rng(7)
flat=np.asarray(Image.open('/mnt/user-data/uploads/Horse model/out/horse_body_flat.png').convert('RGB').resize((W,W),Image.BILINEAR)).astype(np.float32)/255
lum=flat.mean(2); det=np.clip(lum/np.median(lum[M]),0.55,1.45)
det=ndimage.gaussian_filter(det,1.0)

def noise(freq,seed,octaves=3):
    out=np.zeros((W,W),np.float32); amp=1; tot=0
    r=np.random.default_rng(seed)
    for o in range(octaves):
        f=freq*2**o
        g=r.random((int(5*f)+4,int(5*f)+4,int(5*f)+4)).astype(np.float32)
        c=[(P[...,i]+2.5)*f+1 for i in range(3)]
        out+=amp*ndimage.map_coordinates(g,c,order=1,mode='wrap'); tot+=amp; amp*=0.5
    return out/tot
def smooth(a,b,v): t=np.clip((v-a)/(b-a),0,1); return t*t*(3-2*t)
def srgb(c): return np.array(c,np.float32)/255

# body regions (mesh space; head towards -y, ground z=0)
leg = 1-smooth(0.85,1.15,z)                     # below the belly line
head = smooth(-1.05,-1.25,y)*smooth(1.6,1.75,z)
muzzle = smooth(-1.55,-1.72,y)*head
lower = lambda a,b: 1-smooth(a,b,z)              # stockings / points
face_front = np.clip(-N[...,1]*0.6+N[...,2]*0.6,0,1)

def blaze(width=0.045, start=-1.18):
    n=noise(6,11)
    w=width*(0.75+0.5*n)*(1+1.2*smooth(-1.5,-1.82,y))
    return smooth(w,w*0.6,np.abs(x))*smooth(start,start-0.05,y)*head*smooth(0.1,0.35,face_front)

def spots(n, rmin, rmax, seed, region=None, elong=1.0):
    r=np.random.default_rng(seed)
    pts=P[M][r.choice(M.sum(),n*4,replace=False)]
    if region is not None:
        pts=pts[region(pts)][:n]
    else: pts=pts[:n]
    rad=r.uniform(rmin,rmax,len(pts))
    sc=np.array([1,1,elong],np.float32)
    t=cKDTree(pts*sc); d,i=t.query((P*sc).reshape(-1,3),k=1)
    d=d.reshape(W,W); rr=rad[i].reshape(W,W)
    e=noise(14,seed+1)*0.5+0.75
    return smooth(rr*e,rr*e*0.75,d)

def finish(base, name):
    col=base*det[...,None]**0.9
    col=np.clip(col,0,1)
    out=(col*255).astype(np.uint8)
    Image.fromarray(out).save(name)
    return out

def mix(a,b,t): return a*(1-t[...,None])+b*t[...,None]
def fill(c): return np.ones((W,W,3),np.float32)*srgb(c)

coats={}
# 1 palomino: gold, lighter belly and legs, grey-pink muzzle
c=fill((214,158,78))
c=mix(c,fill((230,188,120)),0.5*smooth(1.3,1.0,z)*(1-leg)+0.25*leg)
c=mix(c,fill((196,140,66)),0.3*noise(3,2))
c=mix(c,fill((120,100,95)),muzzle*0.85)
c=mix(c,fill((90,70,55)),lower(0.06,0.12)*0.6)
coats['palomino']=c
# 2 leopard appaloosa: white, chestnut spots, mottled legs and face
c=fill((236,232,224))
sp=spots(800,0.022,0.05,21)
c=mix(c,fill((150,80,45)),sp)
c=mix(c,mix(fill((120,60,35)),fill((40,30,28)),smooth(0.55,0.2,z)),spots(160,0.02,0.05,31,lambda q:q[:,2]<0.9,elong=0.45)*leg)
c=mix(c,fill((130,85,70)),muzzle*0.6*noise(12,4))
c=mix(c,fill((70,55,50)),lower(0.06,0.11)*0.7)
coats['leopard']=c
# 3 blanket appaloosa: black, white blanket over loins and croup with black spots, blaze, one white hind sock
c=fill((16,14,14))
c=mix(c,fill((34,28,26)),0.4*noise(4,5))
bl=smooth(-0.1,0.3,y+0.45*(noise(4,6)-0.5))*smooth(1.32,1.55,z+0.4*(noise(6,8)-0.5))*(1-leg)
bl=np.maximum(bl, smooth(0.55,0.75,y)*smooth(0.45,0.7,z)*smooth(0.15,0.0,x)*smooth(0.6,0.75,noise(9,12)))  # flecks down the right hind
c=mix(c,fill((238,236,232)),bl)
c=mix(c,fill((22,20,20)),spots(90,0.02,0.045,41,lambda q:(q[:,1]>0.0)&(q[:,2]>1.1))*bl)
c=mix(c,fill((240,238,236)),blaze(0.05,-1.25))
sock=lower(0.22,0.3)*smooth(0.6,0.75,y)*smooth(0.0,0.05,x)
c=mix(c,fill((236,234,230)),sock)
coats['blanket']=c
# 4 buckskin: golden tan, black points (legs, muzzle), shaded topline
c=fill((206,160,100))
c=mix(c,fill((170,120,75)),0.45*smooth(1.6,1.85,z)+0.2*noise(3,9))
c=mix(c,fill((215,172,120)),0.35*smooth(1.25,1.0,z)*(1-leg))
pts=lower(0.55,0.85)+0.15*(noise(6,10)-0.5)
c=mix(c,fill((32,25,22)),np.clip(smooth(0.3,0.7,pts),0,1))
c=mix(c,fill((60,45,40)),muzzle*0.8)
coats['buckskin']=c
# 5 black shire: black, blaze, white legs below the knees (feathering)
c=fill((14,13,14))
c=mix(c,fill((30,27,28)),0.35*noise(4,13))
c=mix(c,fill((244,242,238)),blaze(0.085,-1.2))
c=mix(c,fill((220,210,200)),muzzle*0.0)
feather=lower(0.5,0.68)+0.12*(noise(10,14)-0.5)
c=mix(c,fill((240,236,226)),smooth(0.35,0.7,feather))
coats['shire']=c

# 6 chestnut (the user's reference photo): even copper-red all over, legs the same, no blaze, a white coronet on one hind
c=fill((176,86,40))
c=mix(c,fill((190,98,48)),0.35*noise(3,15))
c=mix(c,fill((188,100,54)),0.25*smooth(1.25,1.0,z)*(1-leg))
c=mix(c,fill((150,70,32)),0.35*smooth(1.6,1.85,z))
c=mix(c,fill((120,80,70)),muzzle*0.6)
sock=lower(0.07,0.1)*smooth(0.6,0.75,y)*smooth(0.05,0.0,x)
c=mix(c,fill((238,232,222)),sock)
coats['chestnut']=c
for k,v in coats.items():
    if len(sys.argv)>1 and k not in sys.argv[1:]: continue
    finish(v,'coat_%s.png'%k)
print('ok')
