"""Hype-release economy pacing model (Monte Carlo, 200 seeded players).

Mirrors Traits.luau weights and Tycoon.luau sinks. Usage:
    python3 tools/economy_sim.py "{1:500000,2:150000000}" 3e9 12
Prints median/p10/p90 minutes to each zone and rebirth. A model, not player data.
"""
import random, statistics, sys
R=[(600,1),(250,2.5),(100,6),(35,15),(12,40),(2.7,120),(0.3,500)]
S=[(15,.6),(60,1),(18,1.6),(6,3),(1,8)]
M=[(92,1),(6,3),(2,8)]
ZONE={1:[3,4,5,7],2:[6,8,9,12],3:[9,11,14,16]}
ZM={1:1,2:25,3:600}
def pick(t,boost=1):
    tot=sum(w*(boost if i>=2 and t is R else 1) for i,(w,_) in enumerate(t))
    x=random.random()*tot
    for i,(w,m) in enumerate(t):
        x-=w*(boost if i>=2 and t is R else 1)
        if x<0: return m
    return t[-1][1]
def spark(z,boost=1): return random.choice(ZONE[z])*ZM[z]*pick(R,boost)*pick(S)*pick(M)
def run(zc,rb,rgrowth,catches_per_round=18,slots0=10,hours=3,stormEvery=15*60,slotbase=150,slotg=1.6):
    pen=[];cash=0;zone=1;reb=0;slots=slots0;t=0;events={}
    while t<hours*3600:
        # one 120 s round
        storm = (t % stormEvery) < 60
        for _ in range(catches_per_round):
            v=spark(zone,2.5 if storm else 1)
            if len(pen)<slots: pen.append(v)
            else:
                mi=min(pen)
                if v>mi: pen[pen.index(mi)]=v; cash+=mi*20
                else: cash+=v*20
        rate=sum(pen)*(1+0.5*reb)
        cash+=rate*120; t+=120
        # spend: zone first, then slots, then rebirth
        changed=True
        while changed:
            changed=False
            if zone<3 and cash>=zc[zone]:
                cash-=zc[zone]; zone+=1; events.setdefault('zone%d'%zone,t); changed=True
            cost=round(slotbase*slotg**((slots-10)/2)/10)*10
            if slots<40 and cash>=cost and cash>=cost*3:
                cash-=cost; slots+=2; changed=True
            rc=rb*rgrowth**reb
            if zone==3 and cash>=rc:
                cash=0;zone=1;reb+=1;events.setdefault('rebirth%d'%reb,t);changed=True
    return events
def summary(zc,rb,rg,**kw):
    allev={}
    for i in range(200):
        random.seed(i)
        for k,v in run(zc,rb,rg,**kw).items(): allev.setdefault(k,[]).append(v/60)
    for k in sorted(allev,key=lambda k:statistics.median(allev[k])):
        v=allev[k]; print(f"  {k:9s} reached {len(v):3d}/200  median {statistics.median(v):6.1f} min  p10 {sorted(v)[len(v)//10]:6.1f}  p90 {sorted(v)[len(v)*9//10]:6.1f}")
zc=eval(sys.argv[1]); rb=float(sys.argv[2]); rg=float(sys.argv[3])
summary(zc,rb,rg)
