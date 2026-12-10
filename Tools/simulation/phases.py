from sim import *

def parabola_offset(a,b,c):
    d = a - 2*b + c
    if abs(d) < 1e-12: return 0.0
    return max(-0.5, min(0.5, 0.5*(a-c)/d))
import bisect

def detect3(frames, L, r0f=0.06, debug=False):
    n=len(frames)
    hd=smooth(interpolate([hands(f) for f in frames]))
    sh=smooth(interpolate([shoulders(f) for f in frames]))
    hp=smooth(interpolate([hips(f) for f in frames]))
    T=[f[0] for f in frames]
    def isLow(i): return hd[i] is not None and hp[i] is not None and hd[i][1] > hp[i][1]-0.15*L
    def isHigh(i): return hd[i] is not None and sh[i] is not None and hd[i][1] < sh[i][1]+0.3*L
    speed=[0.0]*n
    for i in range(1,n):
        dt=T[i]-T[i-1]
        if hd[i-1] and hd[i] and dt>0: speed[i]=dist(hd[i-1],hd[i])/dt
    best=None; bestScore=0; lastLow=None; runStart=0; i=0
    while i<n:
        if isLow(i): lastLow=i; i+=1; continue
        if lastLow is None or not isHigh(i): i+=1; continue
        lowExit=lastLow
        runStart=lowExit
        while runStart>0 and isLow(runStart-1): runStart-=1
        j=i; top=i; topY=hd[i][1]
        while j<n and not isLow(j):
            if hd[j] and hd[j][1]<topY: topY=hd[j][1]; top=j
            j+=1
        if j>=n: break
        # --- takeaway: where the hands leave their resting spot ---
        # resting spot = the cluster of positions farthest from the top of the swing
        cand=[k for k in range(runStart, lowExit+1) if hd[k] is not None]
        dmax=max(dist(hd[k],hd[top]) for k in cand)
        cluster=[hd[k] for k in cand if dist(hd[k],hd[top])>=dmax-0.1*L]
        rest=(sum(p[0] for p in cluster)/len(cluster), sum(p[1] for p in cluster)/len(cluster))
        def leave_time(r):
            k=top
            while k>runStart and (hd[k] is None or dist(hd[k],rest)>r): k-=1
            if k>=top or hd[k+1] is None: return T[k],k
            a=dist(hd[k],rest); b=dist(hd[k+1],rest)
            f=(r-a)/(b-a) if b>a else 0
            return T[k]+max(0,min(1,f))*(T[k+1]-T[k]), k
        r0=r0f*L
        t1,k1=leave_time(r0); t2,_=leave_time(4*r0)
        tTake=max(T[runStart], t1-(t2-t1))     # hands accelerate from rest: distance grows with time squared
        takeaway=max(runStart, min(k1, bisect.bisect_right(T,tTake)-1))
        e=j; impact=j; bd=1e9; ds={}
        while e<n and isLow(e):
            if hd[e]:
                d=dist(hd[e],rest); ds[e]=d
                if d<bd: bd=d; impact=e
            e+=1
        downPeak=max(speed[top:j+1])
        if takeaway<top<impact and downPeak>bestScore:
            bestScore=downPeak
            tTop=T[top]
            if 0<top<n-1 and hd[top-1] and hd[top+1]:
                o=parabola_offset(hd[top-1][1],hd[top][1],hd[top+1][1])
                tTop=T[top]+o*((T[top+1]-T[top]) if o>=0 else (T[top]-T[top-1]))
            tImp=T[impact]
            if impact-1 in ds and impact+1 in ds:
                o=parabola_offset(ds[impact-1],ds[impact],ds[impact+1])
                tImp=T[impact]+o*((T[impact+1]-T[impact]) if o>=0 else (T[impact]-T[impact-1]))
            best=(takeaway,top,impact,tTake,tTop,tImp)
        lastLow=e-1; i=e
    return best

def run(frames):
    torso=sorted(dist(shoulders(f),hips(f)) for f in frames); L=torso[len(torso)//2]
    return detect3(frames,L)

if __name__=="__main__":
    f,tr=make_swing(noise=0,fps=120); b=run(f); print("clean 120:",[round(x,3) for x in b[3:]],tr)
    for fps in (30,60,120):
        for noise in (0.0,0.003,0.006,0.012):
            errs=[]; miss=0; te=[]; pe=[]; ie=[]
            for seed in range(40):
                bk=0.75+0.02*(seed%10); dn=0.24+0.01*(seed%7)
                f,tr=make_swing(fps=fps,noise=noise,seed=seed,back=bk,down=dn,waggle=(seed%3==0),practice=(seed%5==0))
                b=run(f)
                tt=(tr['top']-tr['takeaway'])/(tr['impact']-tr['top'])
                if b is None: miss+=1; continue
                errs.append(((b[4]-b[3])/(b[5]-b[4])-tt)/tt*100)
                te.append(b[3]-tr['takeaway']); pe.append(b[4]-tr['top']); ie.append(b[5]-tr['impact'])
            m=sum(errs)/len(errs); w=max(errs,key=abs)
            ms=lambda v: sum(v)/len(v)*1000
            print(f"  fps {fps:3d} noise {noise:.3f}: missed {miss}, tempo err mean {m:+5.1f}% worst {w:+5.1f}% | ms off: takeaway {ms(te):+4.0f} top {ms(pe):+4.0f} impact {ms(ie):+4.0f}")
