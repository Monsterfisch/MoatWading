import sys,struct,pickle,random,heapq,re,time
sys.path.insert(0,r"C:\Users\Monsterfish_\AppData\Local\Temp\shcw\tunnelers")
from t import VAN,EXT
from unicorn import *; from unicorn.x86_const import *
w=sys.argv[1]; E=VAN if w=='v' else EXT
mem,names=pickle.load(open('mem.pkl','rb'))
S=E.find("83 EC 08 55 8B 6C 24 10 81 FD 8F 01 00 00 56 57 8B F1")[0]
P=E.find("39 BE 80 00 00 00 89 BE 3C BB 01 00 57 74")[0]; DOPATH=P-0xF0
b=0x498020; r=lambda a:E.u32(S+a-b)
VALID=r(0x49804b) if 0 else None
def op(a,n): return E.u32(S+(a-b)+n)
VALID=op(0x498048,3); ROWS=op(0x498109,3); DIST=op(0x498120,4); VIS=op(0x498132,4); FLAGS=op(0x4981d7,3); HEIGHT=op(0x4981d0,3); NEI=op(0x4981e9,1); LINKS=op(0x498217,2)
mu=Uc(UC_ARCH_X86,UC_MODE_32)
mu.mem_map(0x400000,0x4000000); mu.mem_map(0x30000000,0x2000000); mu.mem_map(0x10000000,0x200000)
for vs,vsz,po,rsz,n in E.secs: mu.mem_write(vs,E.data[po:po+min(rsz,max(vsz,rsz))])
for a,v in mem.items(): mu.mem_write(a,bytes([v]))
blob=lambda key:[(a,open(f).read()) for a,f in names if key in open(f).read()][0]
PROBE,ptxt=blob('walk_blocked:'); val=lambda k:int(re.search(r'^%s = (\S+)'%k,ptxt,re.M).group(1),16)
PF=val('PATHFINDER'); PCOST=val('PCOST'); FORCE=int(re.search(r'^FORCE = (\S+)',blob('count_loop:')[1],re.M).group(1),16)
u32=lambda a:struct.unpack('<I',mu.mem_read(a,4))[0]
STOP=0x10000000; ST=0x10100000; U=0x10180000; BUF=0x10190000
last=[]
def blk(m,a,n,u):
    last.append(a); del last[:-12]
if len(sys.argv)>2: mu.hook_add(UC_HOOK_BLOCK,blk)
def call(fn,ecx,*args):
    sp=ST; mu.mem_write(sp,struct.pack('<%dI'%(len(args)+1),STOP,*[a&0xffffffff for a in args]))
    mu.reg_write(UC_X86_REG_ESP,sp); mu.reg_write(UC_X86_REG_ECX,ecx)
    try: mu.emu_start(fn,STOP,timeout=20*10**6)
    except UcError as e:
        print(e,'eip',hex(mu.reg_read(UC_X86_REG_EIP)),'esp',hex(mu.reg_read(UC_X86_REG_ESP)),[hex(x) for x in last[-12:]]); sys.exit()
    assert mu.reg_read(UC_X86_REG_EIP)==STOP,hex(mu.reg_read(UC_X86_REG_EIP))
    assert mu.reg_read(UC_X86_REG_ESP)==sp+4+4*len(args),'stack'
    return mu.reg_read(UC_X86_REG_EAX)
WD=200;D=[(0,-1),(1,-1),(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1)]
mu.mem_write(ROWS,b''.join(struct.pack('<iii',y*WD,0,0) for y in range(400)))
mu.mem_write(NEI,b''.join(struct.pack('<8i',*[dy*WD+dx for dx,dy in D]) for y in range(400)))
mu.mem_write(VALID,b''.join((b'\1'*WD+b'\0'*(400-WD)) for y in range(400)))
mu.mem_write(PF+0x1bb38,struct.pack('<I',BUF))
UT=0x6A2
utxt=ptxt
ctxt=blob('have_cost:')[1]; cv=lambda k:int(re.search(r'^%s = (\S+)'%k,ctxt,re.M).group(1),16)
def cost(own,pc=50): return max(1,((own+6)*100+own*pc//2)//(own*pc))
rng=random.Random(5); t0=time.time(); stats={'wade':0,'land':0,'dry':0,'none':0}; bad=0; routes=0; order=[0,0]
N=70
for it in range(500):
    G={}
    for y in range(N+2):
        for x in range(N+2): G[x,y]=2 if x in(0,N+1) or y in(0,N+1) else 0
    wdt=rng.choice([1,1,2,3,4]); c=rng.randrange(15,50); 
    for y in range(1,N+1):
        if rng.random()<.3: c=max(8,min(60,c+rng.choice([-1,1])))
        for k in range(wdt): G[c+k,y]=1
    for g in range(rng.choice([0,1,1,2,3])):
        gy=rng.randrange(1,N)
        for x in range(1,N+1):
            if G[x,gy]==1: G[x,gy]=0
            if G[x,gy+1]==1: G[x,gy+1]=0
    for k in range(rng.choice([0,0,60,400])): 
        q=(rng.randrange(1,N+1),rng.randrange(1,N+1)); G[q]=2
    dry=[q for q in G if G[q]==0]; a=rng.choice(dry); z=rng.choice(dry if rng.random()<.9 else [q for q in G if G[q]==1])
    if a==z: continue
    fl=bytearray(80400*4); ln=bytearray(80400)
    link={}
    for (x,y),v in G.items():
        t=y*WD+x; struct.pack_into('<I',fl,t*4,{0:0,1:0x40000000,2:1}[v])
        if v==0:
            for d,(dx,dy) in enumerate(D):
                if G.get((x+dx,y+dy))==0 and G[x+dx,y]!=2 and G[x,y+dy]!=2: ln[t]|=1<<d
    mu.mem_write(FLAGS,bytes(fl)); mu.mem_write(LINKS,bytes(ln))
    own=rng.choice([2,4,6,10]); F=cost(own)
    def steps(q,wet):
        x,y=q;t=y*WD+x
        for d,(dx,dy) in enumerate(D):
            n=(x+dx,y+dy); g=G.get(n,2)
            if ln[t]>>d&1: yield d,n,1
            elif wet and g!=2 and (g==1 or G[q]==1) and not(dx and dy and (G[x+dx,y]==2 or G[x,y+dy]==2)): yield d,n,F
    def dij(wet):
        dist={a:0};h=[(0,a)]
        while h:
            c0,q=heapq.heappop(h)
            if q==z: return c0
            if c0>dist[q]: continue
            for d,n,cc in steps(q,wet):
                if c0+cc<dist.get(n,1e9): dist[n]=c0+cc; heapq.heappush(h,(c0+cc,n))
        return None
    best,land=dij(True),dij(False)
    mu.mem_write(U,b'\0'*0x1000); mu.mem_write(U+cv('UNIT_TYPE'),struct.pack('<h',22)); mu.mem_write(U+cv('OWN_SPEED'),struct.pack('<H',own))
    got=call(PROBE,0,a[0],a[1],z[0],z[1],U)
    # the last step into the target from/into water may be counted one step short: tolerance F
    if best is None: want=0; kind='none'
    elif land is not None and land<=best: want=0; kind='dry'
    else:
        want=1 if land is None or (land+1)>(best+1)*1.1 else 0; kind='wade' if want else 'land'
    stats[kind]+=1
    if got!=want and not(land and abs((land+1)-(best+1)*1.1)<=F):
        bad+=1; print('PROBE',it,a,z,'F',F,'best',best,'land',land,'got',got,'want',want)
    if best is not None:
        mu.mem_write(PF+8,struct.pack('<4I',a[0],a[1],z[0],z[1])); mu.mem_write(PF+0x80,struct.pack('<4I',0,1,0,0))
        mu.mem_write(FORCE,struct.pack('<I',F)); mu.mem_write(BUF,b'\0'*600)
        n=call(DOPATH,PF,0,0); routes+=1
        raw=mu.mem_read(BUF,600); seq=[(raw[i//2]>>(4*(i&1)))&15 for i in range(n)]
        res=[]
        for s2 in (seq[::-1],seq):
            q=a;c1=0
            for d in s2:
                m={dd:(nn,cc) for dd,nn,cc in steps(q,True)}
                if d not in m: q=None; break
                q,cc=m[d]; c1+=cc
            res.append(q==z and c1<=best+(F if G[z]==1 else 0))
        for k in (0,1): order[k]+=res[k]
order_ok=max(order)
if order_ok<routes: bad+=routes-order_ok
print('order',order)
print(w,'maps',sum(stats.values()),stats,'routes',routes,'BAD',bad,'%.0fs'%(time.time()-t0))
