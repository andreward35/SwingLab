import math, random
from sim import make_swing, ASPECT
# ---- 1. Range-mode live detector (port of RangeSession.step) at 20 fps ----
def live(frames, fps_pose=20):
    phase=("waiting",); last=-1e9; events=[]
    for t,j in frames:
        if t-last < 1/fps_pose: continue
        last=t
        hands=(j["leftWrist"][1]+j["rightWrist"][1])/2; sh=(j["leftShoulder"][1]+j["rightShoulder"][1])/2; hip=(j["leftHip"][1]+j["rightHip"][1])/2
        torso=hip-sh
        if torso<=0.05: continue
        low=hands>hip-0.15*torso; high=hands<sh+0.3*torso
        if phase[0]=="waiting":
            if low: phase=("ready",)
        elif phase[0]=="ready":
            if high: phase=("up",t,t)
        elif phase[0]=="up":
            first,lastH=phase[1],phase[2]
            if t-first>8: phase=("waiting",)
            elif high: phase=("up",first,t)
            elif low: phase=("hit",first,t) if t-lastH<0.8 else ("ready",)
            elif t-lastH>3: phase=("waiting",)
        elif phase[0]=="hit":
            first,imp=phase[1],phase[2]
            if t-imp>=1.2:
                events.append((first, imp, t, (t-first)+2.5)); phase=("waiting",)
    return events
print("LIVE DETECTOR")
for label,kw in [("normal swing",{}),("with waggle",dict(waggle=True)),("practice swing then real",dict(practice=True)),
                 ("quick tempo",dict(back=0.6,down=0.22)),("slow tempo",dict(back=1.3,down=0.4)),("240fps capture",dict(fps=240))]:
    f,tr=make_swing(noise=0.004,hold=2.0,**kw)
    ev=live(f)
    out=[]
    for first,imp,stop,span in ev:
        clip_start=stop-span
        out.append(f"clip {clip_start:.2f}-{stop:.2f}s")
    print(f" {label:26s} true takeaway {tr['takeaway']:.2f} impact {tr['impact']:.2f} -> {len(ev)} clip(s): {', '.join(out)}")

# ---- 2. Club tracker smoothing (port of the Viterbi pass) ----
def viterbi(scores, pen_per_deg=0.006):
    N=180; T=len(scores); peak=max(max(r) for r in scores)
    best=[v/peak for v in scores[0]]; back=[[0]*N for _ in range(T)]
    for t in range(1,T):
        nb=[0]*N
        for j in range(N):
            bv=-1e9; bi=0
            for i in range(N):
                d=abs(i-j); d=N-d if d>N//2 else d
                v=best[i]-d*2*pen_per_deg
                if v>bv: bv=v; bi=i
            nb[j]=bv+scores[t][j]/peak; back[t][j]=bi
        best=nb
    path=[0]*T; path[-1]=max(range(N),key=lambda k:best[k])
    for t in range(T-1,0,-1): path[t-1]=back[t][path[t]]
    return [p*2 for p in path]
def club_test(distractor, dropout, noise, seed=0):
    rnd=random.Random(seed); T=70; truth=[]
    for t in range(T):
        u=t/(T-1)
        if u<0.65: ang=100+ (u/0.65)*190           # backswing: 100 -> 290 deg, slowly
        else: v=(u-0.65)/0.35; ang=290-190*v*v - 30*v # downswing: fast at the end
        truth.append(ang%360)
    scores=[]
    for t in range(T):
        row=[max(0,rnd.gauss(0.5,noise)) for _ in range(180)]
        if rnd.random()>dropout:
            b=int(round(truth[t]/2))%180
            for d,(w) in ((-1,3),(0,8),(1,3)): row[(b+d)%180]+=w
        if distractor: row[40]+=distractor   # something else that moves all the time at a fixed direction (80 deg)
        scores.append(row)
    path=viterbi(scores)
    err=[min(abs(a-b),360-abs(a-b)) for a,b in zip(path,truth)]
    return sum(e<=6 for e in err)/T*100, max(err)
print("CLUB TRACKER SMOOTHING (share of frames within 6 degrees of truth, worst error)")
for label,kw in [("clean",dict(distractor=0,dropout=0,noise=0.3)),
                 ("club missing in 30% of frames",dict(distractor=0,dropout=0.3,noise=0.3)),
                 ("weak fixed distractor",dict(distractor=4,dropout=0.1,noise=0.5)),
                 ("distractor as strong as club",dict(distractor=8,dropout=0.1,noise=0.5)),
                 ("distractor stronger than club",dict(distractor=12,dropout=0.2,noise=1.0))]:
    r=[club_test(seed=s,**kw) for s in range(5)]
    print(f" {label:32s} {sum(x[0] for x in r)/5:5.1f}%   worst {max(x[1] for x in r):.0f} deg")
