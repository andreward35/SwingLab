"""Python port of SwingAnalyzer phase detection + key metrics, run on simulated swings with known answers."""
import math, random

ASPECT = 9/16

def ease(u): return 0.5 - 0.5*math.cos(math.pi*max(0,min(1,u)))

def make_swing(fps=60, rest=1.0, back=0.9, down=0.3, follow=0.45, hold=1.0, noise=0.003, speed=1.0,
               waggle=False, practice=False, early_ext=0.0, stand_up=0.0, sway=0.0, seed=1, face_on=False):
    """Returns (frames, truth). frames: list of (t, joints dict name->(x,y) normalised)."""
    rnd = random.Random(seed)
    frames = []
    segs = []
    if practice: segs += [("rest",0.6),("back",1.1),("down",0.9),("follow",0.6),("lower",0.8)]
    if waggle: segs += [("rest",0.4),("waggle",0.6)]
    segs += [("rest",rest),("back",back),("down",down),("follow",follow),("hold",hold)]
    t = 0.0; truth = {}
    addr = (0.60, 0.63); top = (0.38, 0.27); fin = (0.36, 0.24)
    timeline = []
    for name, dur in segs:
        n = int(round(dur*fps))
        for k in range(n):
            timeline.append((name, k/n))
    # mark truth on the LAST back/down segments
    idx_back = max(i for i,(n,u) in enumerate(timeline) if n=="back" and u==0)
    idx_down = max(i for i,(n,u) in enumerate(timeline) if n=="down" and u==0)
    idx_follow = max(i for i,(n,u) in enumerate(timeline) if n=="follow" and u==0)
    truth = dict(takeaway=idx_back/fps/speed, top=idx_down/fps/speed, impact=idx_follow/fps/speed)
    for i,(name,u) in enumerate(timeline):
        prog_down = 0.0
        if name=="rest" or name=="hold" and False: h = addr
        if name=="rest": h = addr
        elif name=="waggle": h = (addr[0]+0.02*math.sin(u*4*math.pi), addr[1]-0.03*abs(math.sin(u*2*math.pi)))
        elif name=="back": e=ease(u); h=(addr[0]+(top[0]-addr[0])*e - 0.05*math.sin(math.pi*e), addr[1]+(top[1]-addr[1])*e)
        elif name=="down": e=u*u; prog_down=e; h=(top[0]+(addr[0]-top[0])*e - 0.02*math.sin(math.pi*e), top[1]+(addr[1]-top[1])*e)
        elif name=="follow": e=1-(1-u)**2; prog_down=1; h=(addr[0]+(fin[0]-addr[0])*e, addr[1]+(fin[1]-addr[1])*e)
        elif name=="hold": prog_down=1; h=fin
        elif name=="lower": e=ease(u); h=(fin[0]+(addr[0]-fin[0])*e, fin[1]+(addr[1]-fin[1])*e)
        hipx = 0.46 + early_ext*prog_down*0.2*ASPECT/ASPECT   # early_ext in torso-lengths, torso=0.2 (y units)
        hipx = 0.46 + (early_ext*0.2/ASPECT)*prog_down
        back_prog = ease(u) if name=="back" else (1 if name in("down",) else 0)
        if face_on: hipx = 0.5 - (sway*0.2/ASPECT)*(back_prog if name=="back" else (1-u if name=="down" else 0))
        shx = hipx + (0.16/ASPECT)*(1 - stand_up*prog_down) if not face_on else hipx
        shy = 0.55 - 0.2*math.cos(math.asin(min(1,0.16*(1-stand_up*prog_down)/0.2))) if not face_on else 0.35
        j = {
            "leftShoulder": (shx-0.01, shy), "rightShoulder": (shx+0.01, shy), "neck": (shx, shy-0.01),
            "nose": (shx+0.03, shy-0.07),
            "leftHip": (hipx-0.01, 0.55), "rightHip": (hipx+0.01, 0.55), "root": (hipx,0.55),
            "leftWrist": (h[0]-0.005, h[1]), "rightWrist": (h[0]+0.005, h[1]),
        }
        j = {k:(x+rnd.gauss(0,noise), y+rnd.gauss(0,noise)) for k,(x,y) in j.items()}
        frames.append((i/fps/speed, j))
    return frames, truth

# ---------- port of SwingAnalyzer ----------
def P(fr, name): 
    q = fr[1].get(name); 
    return None if q is None else (q[0]*ASPECT, q[1])
def mid(a,b):
    if a and b: return ((a[0]+b[0])/2,(a[1]+b[1])/2)
    return a or b
def shoulders(fr): return mid(P(fr,"leftShoulder"),P(fr,"rightShoulder")) or P(fr,"neck")
def hips(fr): return mid(P(fr,"leftHip"),P(fr,"rightHip")) or P(fr,"root")
def hands(fr): return mid(P(fr,"leftWrist"),P(fr,"rightWrist"))
def dist(a,b): return math.hypot(a[0]-b[0],a[1]-b[1])
def interpolate(raw):
    out=list(raw); last=None
    for i,c in enumerate(raw):
        if c is None: continue
        if last is not None and i-last>1:
            p=raw[last]
            for k in range(last+1,i):
                f=(k-last)/(i-last); out[k]=(p[0]+(c[0]-p[0])*f,p[1]+(c[1]-p[1])*f)
        last=i
    return out
def smooth(s,r=2):
    out=[]
    for i in range(len(s)):
        if s[i] is None: out.append(None); continue
        pts=[s[k] for k in range(max(0,i-r),min(len(s)-1,i+r)+1) if s[k] is not None]
        out.append((sum(p[0] for p in pts)/len(pts), sum(p[1] for p in pts)/len(pts)))
    return out

def detect(frames, L, variant="v1"):
    n=len(frames)
    hd=smooth(interpolate([hands(f) for f in frames]))
    sh=smooth(interpolate([shoulders(f) for f in frames]))
    hp=smooth(interpolate([hips(f) for f in frames]))
    def isLow(i): return hd[i] is not None and hp[i] is not None and hd[i][1] > hp[i][1]-0.15*L
    def isHigh(i): return hd[i] is not None and sh[i] is not None and hd[i][1] < sh[i][1]+0.3*L
    speed=[0.0]*n
    for i in range(1,n):
        dt=frames[i][0]-frames[i-1][0]
        if hd[i-1] and hd[i] and dt>0: speed[i]=dist(hd[i-1],hd[i])/dt
    best=None; bestScore=0; lastLow=None; i=0
    while i<n:
        if isLow(i): lastLow=i; i+=1; continue
        if lastLow is None or not isHigh(i): i+=1; continue
        lowExit=lastLow
        j=i; top=i; topY=hd[i][1]
        while j<n and not isLow(j):
            if hd[j] and hd[j][1]<topY: topY=hd[j][1]; top=j
            j+=1
        if j>=n: break
        peakIdx=lowExit
        for k in range(lowExit,top+1):
            if speed[k]>speed[peakIdx]: peakIdx=k
        peak=speed[peakIdx]
        k=peakIdx
        if variant=="v1":
            while k>0 and speed[k]>0.1*peak: k-=1
        else:
            # v2: hands must have stayed put: walk back until displacement from a trailing rest position is small
            while k>0 and speed[k]>0.1*peak: k-=1
            # refine: require 3 consecutive slow frames
            while k>2 and not (speed[k]<=0.1*peak and speed[k-1]<=0.1*peak and speed[k-2]<=0.1*peak):
                k-=1
                if speed[k] > 0.5*peak: break
        takeaway=k
        e=j; impact=j; bd=1e9
        addr=hd[takeaway]
        while e<n and isLow(e):
            if addr and hd[e]:
                d=dist(hd[e],addr)
                if d<bd: bd=d; impact=e
            e+=1
        downPeak=max(speed[top:j+1])
        if takeaway<top<impact and downPeak>bestScore:
            bestScore=downPeak; best=(takeaway,top,impact,hd)
        lastLow=e-1; i=e
    return best

def analyze(frames, variant="v1"):
    torso=sorted(dist(shoulders(f),hips(f)) for f in frames)
    L=torso[len(torso)//2]
    ph=detect(frames,L,variant)
    if not ph: return None
    tk,tp,im,hd=ph
    t=lambda i: frames[i][0]
    def avg(fn,i,r=2):
        pts=[fn(frames[k]) for k in range(max(0,i-r),min(len(frames)-1,i+r)+1)]
        pts=[p for p in pts if p]
        return (sum(p[0] for p in pts)/len(pts), sum(p[1] for p in pts)/len(pts))
    def spine(i):
        s=avg(shoulders,i); h=avg(hips,i)
        return math.degrees(math.atan2(s[0]-h[0], h[1]-s[1]))
    res=dict(takeaway=t(tk),top=t(tp),impact=t(im),
             tempo=(t(tp)-t(tk))/(t(im)-t(tp)),
             spineAddr=spine(tk), posture=spine(im)-spine(tk),
             hipDrift=(avg(hips,im)[0]-avg(hips,tk)[0])/L*100,
             swayFO=-(avg(hips,tp)[0]-avg(hips,tk)[0])/L*100, L=L)
    return res

if __name__=="__main__":
    def show(label, truth, r):
        if r is None: print(f"{label:34s} NOT DETECTED"); return
        tt=(truth['top']-truth['takeaway'])/(truth['impact']-truth['top'])
        print(f"{label:34s} tk {r['takeaway']:.2f}/{truth['takeaway']:.2f} top {r['top']:.2f}/{truth['top']:.2f} imp {r['impact']:.2f}/{truth['impact']:.2f} tempo {r['tempo']:.2f}/{tt:.2f} spine {r['spineAddr']:.0f} post {r['posture']:+.0f} hip {r['hipDrift']:+.0f}")
    for variant in ("v1",):
        print("variant",variant)
        for noise in (0.0,0.003,0.006,0.012):
            errs=[]
            for seed in range(20):
                f,tr=make_swing(noise=noise,seed=seed); r=analyze(f,variant)
                tt=(tr['top']-tr['takeaway'])/(tr['impact']-tr['top'])
                errs.append(None if r is None else r['tempo']-tt)
            ok=[e for e in errs if e is not None]
            print(f" noise {noise}: detected {len(ok)}/20  tempo err mean {sum(ok)/len(ok):+.2f}  worst {max(ok,key=abs):+.2f}")
        f,tr=make_swing(); show("clean 60fps",tr,analyze(f,variant))
        f,tr=make_swing(fps=30); show("30fps",tr,analyze(f,variant))
        f,tr=make_swing(fps=240,speed=1); show("240fps realtime",tr,analyze(f,variant))
        f,tr=make_swing(fps=30,speed=0.125); show("slow-mo 8x baked",tr,analyze(f,variant))
        f,tr=make_swing(waggle=True); show("waggle first",tr,analyze(f,variant))
        f,tr=make_swing(practice=True); show("practice swing first",tr,analyze(f,variant))
        f,tr=make_swing(early_ext=0.2,stand_up=0.3); show("early ext 20% + stand up",tr,analyze(f,variant))
        f,tr=make_swing(back=0.6,down=0.3); show("tempo 2:1",tr,analyze(f,variant))
        f,tr=make_swing(back=1.2,down=0.3); show("tempo 4:1",tr,analyze(f,variant))
        f,tr=make_swing(rest=0.15); show("short rest 0.15s",tr,analyze(f,variant))
        f,tr=make_swing(face_on=True,sway=0.2); r=analyze(f,variant); print(" face-on sway 20% ->", None if r is None else round(r['swayFO'],1))
