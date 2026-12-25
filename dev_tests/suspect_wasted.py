"""What the AI suspect does while it is slow, and how long: suspect_wasted.py <boxtest.json> ..."""
import json,sys,collections
for f in sys.argv[1:]:
  for t in json.load(open(f,encoding='utf-8'))['tries']:
    tr=t['trace']; log=t.get('driverLog') or []; ev=[]
    for q in log:
        if isinstance(q,dict): ev.append((q.get('time') or q.get('t') or 0,q.get('text') or q.get('doing') or str(q)))
        else: ev.append((q[0],q[1]))
    spans=[];s=None
    for a in tr:
        if a[1]<3:
            if s is None: s=a[0]
        elif s is not None:
            if a[0]-s>2: spans.append((s,a[0]))
            s=None
    if s is not None: spans.append((s,tr[-1][0]))
    print('=====',f[-15:-5],'mode',t['mode'],'length %.0f s'%tr[-1][0],t.get('reason'),'| slow or standing %.0f s in %d stretches'%(sum(b-a for a,b in spans),len(spans)))
    for a,b in spans[:12]: print('   %.0f-%.0f s:'%(a,b),' > '.join(x[1] for x in ev if a-1<=x[0]<=b)[:260])
