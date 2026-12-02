import numpy as np
z=np.load('/mnt/user-data/uploads/Horse model/out/horse_mesh.npz')
co=z['co']; ls=z['ls']; lt=z['lt']; lv=z['lv']; uv=z['uv']; mi=z['mi']
W=2048
P=np.zeros((W,W,3),np.float32); NM=np.zeros((W,W,3),np.float32); vn=np.load("vn.npy"); M=np.zeros((W,W),bool)
# vertex normals for body
tri=[];tuv=[]
for s,t,m in zip(ls,lt,mi):
    if m!=0: continue
    for k in range(1,t-1):
        tri.append((lv[s],lv[s+k],lv[s+k+1])); tuv.append((s,s+k,s+k+1))
tri=np.array(tri); tuv=np.array(tuv)
for (a,b,c),(ua,ub,uc) in zip(tri,tuv):
    p=np.array([uv[ua],uv[ub],uv[uc]])*[W,W]; p[:,1]=W-p[:,1]
    x0,y0=np.floor(p.min(0)).astype(int); x1,y1=np.ceil(p.max(0)).astype(int)
    x0=max(x0-1,0);y0=max(y0-1,0);x1=min(x1+1,W-1);y1=min(y1+1,W-1)
    xs,ys=np.meshgrid(np.arange(x0,x1+1)+0.5,np.arange(y0,y1+1)+0.5)
    v0=p[1]-p[0]; v1=p[2]-p[0]; den=v0[0]*v1[1]-v1[0]*v0[1]
    if abs(den)<1e-9: continue
    dx=xs-p[0,0]; dy=ys-p[0,1]
    l1=(dx*v1[1]-v1[0]*dy)/den; l2=(v0[0]*dy-dx*v0[1])/den; l0=1-l1-l2
    e=-0.02
    ins=(l0>=e)&(l1>=e)&(l2>=e)
    if not ins.any(): continue
    pos=l0[...,None]*co[a]+l1[...,None]*co[b]+l2[...,None]*co[c]; nrm=l0[...,None]*vn[a]+l1[...,None]*vn[b]+l2[...,None]*vn[c]
    yy=(ys-0.5).astype(int); xx=(xs-0.5).astype(int)
    P[yy[ins],xx[ins]]=pos[ins]; NM[yy[ins],xx[ins]]=nrm[ins]; M[yy[ins],xx[ins]]=True
# dilate to fill seams
from scipy import ndimage
idx=ndimage.distance_transform_edt(~M,return_distances=False,return_indices=True)
Pd=P[idx[0],idx[1]]
np.save("pos.npy",Pd); np.save("nrm.npy",NM[idx[0],idx[1]]); np.save('mask.npy',M)
print(M.mean())
