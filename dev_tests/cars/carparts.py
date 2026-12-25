"""Reads the jbeam files of the game (read only) and checks our own car configurations against them.
python carparts.py tree <model> <config or path>      the parts of a configuration, as the game fills them in
python carparts.py options <model> <slot regex>       what fits into the slots
python carparts.py check                              every .pc in policecommand/vehicles"""
import zipfile,re,sys,os,glob,json
G='C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/content/vehicles/'
_tk=re.compile(r'\s+|,|:|//[^\n]*|/\*.*?\*/|("(?:[^"\\]|\\.)*")|([{}\[\]])|([^\s,:"{}\[\]]+)',re.S)
def sj(b):
    t=b.decode('utf8','replace') if isinstance(b,bytes) else b;st=[];root=None
    for m in _tk.finditer(t):
        q,br,w=m[1],m[2],m[3]
        if q is None and br is None and w is None: continue
        if br in('}',']'):
            st.pop()
            if not st: break
            continue
        if q is not None: v=q[1:-1]
        elif br=='{': v={}
        elif br=='[': v=[]
        else:
            v={'true':True,'false':False,'null':None}.get(w,w)
            if v is w:
                try: v=float(w)
                except ValueError: pass
        if not st: root=v
        else:
            top=st[-1]
            if isinstance(top[0],dict):
                if top[1] is None: top[1]=v; continue
                top[0][top[1]]=v; top[1]=None
            else: top[0].append(v)
        if br: st.append([v,None])
    return root or {}
_db={}
def db(model):
    if model in _db: return _db[model]
    out={}
    for zf in ('common','%s'%model):
        z=zipfile.ZipFile(G+zf+'.zip')
        for n in z.namelist():
            if n.lower().endswith('.jbeam'):
                for k,v in sj(z.read(n)).items():
                    if isinstance(v,dict): out[k]=v; v['_file']=n
    _db[model]=out; return out
def aslist(x): return x if isinstance(x,list) else [x] if x else []
def slots(p):
    r=[]
    if p.get('slots2'):
        h=p['slots2'][0]
        for s in p['slots2'][1:]:
            if not isinstance(s,list): continue
            d=dict(zip(h,s)); o=s[-1] if isinstance(s[-1],dict) else {}
            r.append((d['name'],aslist(d.get('allowTypes')),aslist(d.get('denyTypes')),d.get('default') or '',d.get('description') or '',o.get('coreSlot') or False))
    for s in (p.get('slots') or [])[1:]:
        if isinstance(s,list): o=s[-1] if isinstance(s[-1],dict) else {}; r.append((s[0],[s[0]],[],s[1],s[2] if len(s)>2 else '',o.get('coreSlot') or False))
    return r
def types(p): return aslist(p.get('slotType'))
def fits(p,s): t=types(p); return any(x in s[1] for x in t) and not any(x in s[2] for x in t)
def pc(model,c):
    if c.endswith('.pc'): return sj(open(c,'rb').read())
    return sj(zipfile.ZipFile(G+model+'.zip').read('vehicles/%s/%s.pc'%(model,c)))
def flat(conf):
    """slot path or slot name -> part"""
    out={}
    def walk(node,path):
        for name,c in (node.get('children') or {}).items():
            part=c.get('chosenPartName',''); p=path+name+'/'
            out[p]=part; walk(c,p)
    if conf.get('partsTree'): walk(conf['partsTree'],'/')
    for k,v in (conf.get('parts') or {}).items(): out[k]=v
    return out
def build(model,conf,err=None):
    """[(path, slot, part, depth, chosen)] as the game does it: chosen in the file, else the default of the slot"""
    D=db(model); want=flat(conf); used=set(); out=[]; err=err if err is not None else []
    root=conf.get('mainPartName') or next(k for k,p in D.items() if 'main' in types(p) and p['_file'].startswith('vehicles/'+model+'/'))
    def go(name,path,depth):
        for s in slots(D[name]):
            p=path+s[0]+'/'; key=p if p in want else s[0] if s[0] in want else None
            part=want[key] if key else s[3]
            if key: used.add(key)
            if part=='none': part=''
            if part and part not in D: err.append('%s: no part %s'%(p,part)); part=''
            elif part and not fits(D[part],s): err.append('%s: %s does not fit (%s into %s)'%(p,part,types(D[part]),s[1])); part=''
            if s[5] and not part: err.append('%s: core slot is empty'%p)
            out.append((p,s,part,depth,key is not None))
            if part: go(part,p,depth+1)
    out.append(('/',('main',),root,0,True)); go(root,'/',1)
    for k in want:
        if k not in used: err.append('%s%s = %s: there is no such slot'%('' if want[k] else '(empty) ',k,want[k]))
    return out
def name(D,p): return (D[p].get('information') or {}).get('name','') if p in D else ''
def weight(D,tree):
    w=0
    return w
if __name__=='__main__':
    c=sys.argv[1]
    if c=='tree':
        m=sys.argv[2]; e=[]; t=build(m,pc(m,sys.argv[3]),e); D=db(m); f=re.compile(sys.argv[4] if len(sys.argv)>4 else '.')
        for p,s,part,d,ch in t:
            if f.search(p+' '+part): print('%s%s = %s%s  [%s]'%('  '*d,s[0],part,'' if ch else ' (default)',name(D,part)))
        for x in e: print('!!',x)
    elif c=='options':
        m=sys.argv[2]; D=db(m); f=re.compile(sys.argv[3]); seen={}
        for k,p in D.items():
            for t in types(p):
                if f.search(t) : seen.setdefault(t,[]).append(k)
        for t,l in sorted(seen.items()): print(t,':',', '.join('%s [%s]'%(k,name(D,k)) for k in l))
    elif c=='check':
        bad=0
        for f in sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','policecommand','vehicles','*','*.pc'))):
            m=os.path.basename(os.path.dirname(f)); e=[]; conf=json.load(open(f)); t=build(m,conf,e); D=db(m)
            got=[x[2] for x in t if x[2]]; path=[(x[0],x[2]) for x in t]
            def need(what,rx):
                l=[b for a,b in path if b and re.search(rx,a.split('/')[-2] if a!='/' else '')]
                if not l: e.append('nothing for '+what)
                return l
            need('engine',r'_engine$'); need('engine management',r'_ecu$'); need('long block',r'internals$'); need('fuel',r'fueltank'); need('radiator',r'radiator$'); need('gearbox',r'transmission$|transaxle$'); need('lightbar',r'^us_lightbar$'); need('siren',r'soundscape_siren')
            need('front tyres',r'^tire_F'); need('rear tyres',r'^tire_R'); need('exhaust',r'exhaust'); need('front final drive',r'finaldrive_F'); need('rear final drive',r'finaldrive_R'); need('steering',r'steering'); need('livery',r'paint_design')
            has=set(k for k,v in path)
            info=json.load(open(os.path.join(os.path.dirname(f),'info_'+os.path.basename(f)[:-3]+'.json')))
            if info['Config Type']!='Police': e.append('no police car')
            empty=[a for a,b in path if not b and re.search('door_|fender_|hood$|windshield|bumper_|trunk|tailgate$|_glass|glass_|seat_F|steer$|shaft',a.split('/')[-2] if a!='/' else '')]
            print('%s %s: %d parts, %s'%(m,os.path.basename(f),len(got),'ok' if not e else 'WRONG')); bad+=len(e)
            for x in e: print('   !!',x)
            print('   empty:',', '.join(x.split('/')[-2] for x in empty))
        print('RESULT:', 'all ok' if not bad else '%d faults'%bad); sys.exit(bad>0)
