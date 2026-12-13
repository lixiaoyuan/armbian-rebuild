"""Offline D-3588 DTB builder and structural comparator. No board writes."""
import argparse, hashlib, struct, subprocess, tempfile
from pathlib import Path
BASE='f891f721441327d4234427cc8383b959812a22787cda1a256888b0e6fc115b31'
REF='8d8071d65e6df60c13701db7ee825f66b518c0d01895e312c9a448599e630b77'
SRC=Path(__file__).resolve().parent/'src'
def require(ok,text):
    if not ok: raise ValueError(text)
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def num(raw): return int.from_bytes(raw,'big')
def parse(path):
    b=path.read_bytes(); magic,size,i,strings,rsv,ver,_,cpu,_,_=struct.unpack_from('>10I',b)
    require(magic==0xd00dfeed and size<=len(b) and ver>=17,'invalid FDT')
    end=rsv
    while b[end:end+16]!=bytes(16):
        end+=16;require(end+16<=size,'invalid reservations')
    tree={}; stack=[]
    while i<size:
        tag=num(b[i:i+4]);i+=4
        if tag==1:
            j=b.index(0,i);stack.append(b[i:j].decode());i=(j+4)&~3
            node='/'.join(stack) or '/';require(node not in tree,node);tree[node]={}
        elif tag==2: stack.pop()
        elif tag==3:
            n,o=struct.unpack_from('>II',b,i);i+=8;o+=strings;key=b[o:b.index(0,o)].decode()
            props=tree['/'.join(stack) or '/'];require(key not in props,key);props[key]=b[i:i+n];i=(i+n+3)&~3
        elif tag==4: continue
        elif tag==9 and not stack: return tree,(cpu,b[rsv:end])
        else: raise ValueError('malformed structure')
    raise ValueError('missing end')
def symbol(t,name):return t['/__symbols__'][name].rstrip(b'\0').decode()
def refs(t):
    table={}
    for path,props in t.items():
        if 'phandle' in props:
            k=num(props['phandle']);require(0<k<0xffffffff and k not in table,path);table[k]=path
    return table
def semantic(t,node,skip=()):
    table=refs(t); data={};props=t[node]
    for key,v in props.items():
        if key in skip or key=='phandle':continue
        if key in ('clocks','assigned-clocks','resets','power-domains','iommus','sram','pm_qos','interrupt-parent'):
            cells=list(struct.unpack('>'+str(len(v)//4)+'I',v))
            stride=2 if key in ('clocks','assigned-clocks','resets','power-domains') else 1
            for i in range(0,len(cells),stride):cells[i]=table[cells[i]]
            v=cells
        data[key]=v
    if 'interrupts' in props and 'interrupt-parent' not in data:data['interrupt-parent']=[table[num(t['/']['interrupt-parent'])]]
    return data
def verify(base,ref,target,kind):
    b,bres=parse(base); r,_=parse(ref); t,tres=parse(target)
    require(bres==tres,'boot CPU or memory reservations changed')
    stars=['av1d_mmu'] if kind=='A1' else ['vdec0','vdec1','vdec0_mmu','vdec1_mmu']
    if kind=='R2':stars+=['vdec0_sram','vdec1_sram']
    require(set(t)-set(b)=={symbol(r,n) for n in stars},'unexpected node delta')
    for path,props in b.items():
        require(path in t and props.items()<=t[path].items(),f'baseline changed: {path}')
        allowed=set(stars) if path=='/__symbols__' else {'iommus'} if kind=='A1' and path==symbol(b,'av1d') else set()
        require(set(t[path])-set(props)==allowed,f'property delta: {path}')
    for name in stars+(['av1d'] if kind=='A1' else []):
        node=symbol(t,name);require(node==symbol(r,name),name)
        a=semantic(t,node); expected=semantic(r,node,('sram',) if kind=='R1' else ())
        require(a==expected,f'{node}: differences {sorted(k for k in a.keys()|expected.keys() if a.get(k)!=expected.get(k))}')
    if kind=='R2':
        node=symbol(t,'system_sram2');require(semantic(t,node)==semantic(r,node),'SRAM mismatch')
        require(not any(p.startswith(node+'/') for p in b),'existing SRAM allocation')
        regs=[struct.unpack('>II',t[symbol(t,n)]['reg']) for n in stars[-2:]]
        require(regs[0][0]==0 and sum(regs[0])==regs[1][0] and sum(regs[1])==num(t[node]['reg'][8:]),'SRAM overlap/gap')
    for idx in ([23] if kind=='A1' else [14,15]):
        prefix=symbol(t,'power')+'/'
        nodes=[p for p,z in t.items() if p.startswith(prefix) and num(z.get('reg',b''))==idx]
        require(nodes,f'missing power domain {idx}')
        for p in nodes:require(semantic(t,p)==semantic(r,p),f'power domain mismatch: {p}')
    print(kind,'PASS',len(b),'baseline nodes preserved;',len(stars),'new nodes;',digest(target))
def build(base,ref,out):
    require(digest(base)==BASE and digest(ref)==REF,'wrong base/reference; do not force')
    out=out.resolve();require(not any(str(out).startswith('/'+s+'/') or str(out)=='/'+s for s in ('boot','sys','dev','proc')),'not an offline directory')
    out.mkdir(exist_ok=False)
    with tempfile.TemporaryDirectory() as temp:
        d=Path(temp)
        for n in ['R1','sram','A1']:
            subprocess.run(['dtc','-@','-I','dts','-O','dtb','-o',d/(n+'.dtbo'),SRC/(n+'.dts')],check=True)
        for k,parts in [('R1',['R1']),('R2',['R1','sram']),('A1',['A1'])]:
            f=d/('rk3588-lz-d3588-'+k+'.dtb')
            subprocess.run(['fdtoverlay','-i',base,'-o',f,*[d/(s+'.dtbo') for s in parts]],check=True)
            verify(base,ref,f,k)
        for f in d.glob('*.dtb'):(out/f.name).write_bytes(f.read_bytes())
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    for key in ['base','reference','new_output']:p.add_argument(key,type=Path)
    a=p.parse_args(); build(a.base,a.reference,a.new_output)
