"""Dry run of a UCP module's enable() against the real exe bytes.

usage: python dryrun.py v|e [module folder]
core.* is faked: reads come from the exe image, writes go to a dict, allocateAssembly rejects
values outside 0..0xFFFFFFFF and assembles every script exactly like core.assemble (value lines
prepended in pairs() order, use32/org) with UCP's own fasm.dll (through 32-bit PowerShell).
"""
import sys, re, struct, os, subprocess
sys.path.insert(0, r'C:/Users/Monsterfish_/AppData/Local/Temp/shcw/autosave/py')
from shc import VAN, EXT
try:
    import lupa.lua54 as lupa  # UCP runs Lua 5.4; plain "import lupa" picks lua55 (const loop vars)
except ImportError:
    import lupa

which = sys.argv[1]
mod = sys.argv[2] if len(sys.argv) > 2 else r'H:\shc-modding\spectator-switch\module'
E = VAN if which == 'v' else EXT
FASM_PS = r'C:\Users\Monsterfish_\AppData\Local\Temp\claude\s\592450151381\scratchpad\w\fasmb.ps1'
PS32 = r'C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
L = lupa.LuaRuntime(unpack_returned_tuples=True)
alloc = [0x30000000]
mem = {}


def rd(a, n):
    out = bytearray()
    for i in range(n):
        if a + i in mem:
            out.append(mem[a + i])
        else:
            o = E.va2off(a + i)
            out.append(E.data[o] if o is not None and o < len(E.data) else 0)
    return bytes(out)


def wr(a, bs):
    for i, b in enumerate(bs):
        mem[int(a) + i] = int(b) & 0xFF


def allocate(n, z=None):
    a = alloc[0]
    alloc[0] += (int(n) + 15) // 16 * 16 + 16
    return a


count = [0]
failures = []
names = []


def allocateAssembly(script, values):
    script = str(script)
    for k, v in values.items():
        if not isinstance(v, int) or v < 0 or v > 0xFFFFFFFF:
            raise Exception('bad value %s=%s' % (k, v))
    count[0] += 1
    for k, v in values.items():
        script = '%s = 0x%X\n' % (k, v) + script
    here = allocate(8192)
    script = 'use32\norg 0x%X\n' % here + script
    fn = os.path.abspath('dry_%d.asm' % count[0])
    open(fn, 'w').write(script)
    r = subprocess.run([PS32, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', FASM_PS, fn],
                       capture_output=True, text=True)
    res = (r.stdout.splitlines() or ['?'])[0]
    if res != 'result 0':
        failures.append((count[0], res, fn))
    print('assembly', count[0], res)
    if res=='result 0':
        wr(here, open(fn+'.bin','rb').read()); names.append((here, fn))
    return here


def scanForAOB(p, mn=None, mx=None):
    h = E.find(re.sub(r'\?\?', '?', p))
    h = [x for x in h if (mn is None or x >= mn) and (mx is None or x <= mx)]
    return h[0] if h else 0


def matchesAOB(p, a):
    toks = str(p).split()
    data = rd(int(a), len(toks))
    for t, b in zip(toks, data):
        if t != '?' and t != '??' and int(t, 16) != b:
            return False
    return True
def AOBScan(p, mn=None, mx=None):
    a = scanForAOB(p)
    if not a:
        raise RuntimeError('AOB not found: ' + p)
    return a


def writeCode(a, t, *rest):
    bs = []
    for i in range(1, len(t) + 1):
        x = t[i]
        if lupa.lua_type(x) == 'table':
            bs += [x[j] for j in range(1, len(x) + 1)]
        else:
            bs.append(x)
    wr(a, bs)


G = L.globals()
G.core = L.table(
    readInteger=lambda a: struct.unpack('<i', rd(int(a), 4))[0],
    readByte=lambda a: rd(int(a), 1)[0],
    readBytes=lambda a, n: L.table(*list(rd(int(a), int(n)))),
    writeInteger=lambda a, v: wr(a, struct.pack('<I', int(v) & 0xFFFFFFFF)),
    writeBytes=lambda a, t: wr(a, [t[i] for i in range(1, len(t) + 1)]),
    writeByte=lambda a, v: wr(a, [int(v)]),
    writeCodeSmallInteger=lambda a, v: None, writeSmallInteger=lambda a, v: wr(a, struct.pack('<H', int(v) & 0xFFFF)),
    allocate=allocate, allocateCode=lambda t: allocate(64), allocateAssembly=allocateAssembly,
    scanForAOB=scanForAOB, AOBScan=AOBScan, matchesAOB=matchesAOB, writeCode=writeCode, writeCodeBytes=writeCode,
    readSmallInteger=lambda a: struct.unpack('<h', rd(int(a), 2))[0],
    itob=lambda v: L.table(*list(struct.pack('<I', int(v) & 0xFFFFFFFF))),
    getRelativeAddress=lambda f, t, o: int(t) - int(f) + int(o),
    detourCode=lambda f, a, s: None, exposeCode=lambda a, n, c: (lambda *x: 0))
logs = []
G.log = lambda lvl, msg: (logs.append(str(msg)), print('LOG', msg))
G.INFO, G.WARNING, G.ERROR = 'INFO', 'WARN', 'ERROR'
import yaml as _pyyaml
def _tolua(v):
    if isinstance(v, dict): return L.table_from({k: _tolua(x) for k, x in v.items()})
    if isinstance(v, list): return L.table_from([_tolua(x) for x in v])
    return v
G.yaml = L.table(parse=lambda text: _tolua(_pyyaml.safe_load(text)))
G.data = L.table(version=L.table(isExtreme=lambda: which == 'e', getGameLanguage=lambda: 'English'))
callbacks = []
G.hooks = L.table(registerHookCallback=lambda n, f: callbacks.append(f))
G.modules = L.table(textResourceModifier=L.table(SetText=lambda self, g, e, t: True))
L.execute('''
modules['map-extensions'] = {
  requiredStateVersion = function() return 1 end,
  requiredStateMapPolicyVersion = function() return 1 end,
  getNativeSaveInterface = function() return {failureHandling = 1, readContext = 1} end,
  registerRequiredState = function() return true end,
  registerSection = function() return true end,
}
core.readString = function(a, n) return string.rep('\0', n) end
''')
folder = mod.replace('\\', '/')
L.execute("""
core.compile = function(code) local out = {}
  for _, x in ipairs(code) do if type(x) == 'table' then for _, y in ipairs(x) do out[#out+1] = y end else out[#out+1] = x end end
  return out end
core.writeString = function() end
core.writeCodeInteger = function(a, v) core.writeInteger(a, v) end
ucp = ucp or {}; ucp.internal = ucp.internal or {}
ucp.internal.getMainImageRange = function() return 0x400000, 0x3000000 end
userdata = userdata or { interface = function() return { exists=function() return false end, get=function() end, put=function() end } end }
""")
L.execute('package.path = [[' + folder + '/?.lua;]] .. package.path')
L.execute('local real = io.open; io.open = function(n, m) n = n:gsub("^ucp/modules/[^/]+/", [['
          + folder + '/]]) return real(n, m) end')
M = L.execute(open(os.path.join(mod, 'init.lua'), encoding='utf8').read())
if isinstance(M, tuple): M = M[0]  # modules may return (table, {public = ...})
cfg = os.environ.get('DRYCFG')
M.enable(M, L.execute('return ' + cfg) if cfg else L.table(key='S'))
print("callbacks", len(callbacks))
for f in callbacks:
    f()
print(which, 'assemblies', count[0], 'failures', failures)

import pickle
pickle.dump((dict(mem), names), open('mem.pkl','wb'))
