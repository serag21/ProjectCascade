import json, re, os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
d = json.loads((ROOT / 'creature_spec.json').read_text(encoding='utf-8'))
OUT = ROOT / 'SparkArt' / 'CreatureSpec'
ident = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*$')
KW = {'and','break','do','else','elseif','end','false','for','function','if','in','local','nil','not','or','repeat','return','then','true','until','while'}
def lua(v, ind=0):
    pad = '\t'*(ind+1)
    if v is None: return 'nil'
    if isinstance(v, bool): return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return repr(int(v)) if float(v).is_integer() else ('%.4f' % v).rstrip('0').rstrip('.')
    if isinstance(v, str): return json.dumps(v)
    if isinstance(v, list):
        if all(isinstance(x, (int, float)) and not isinstance(x, bool) for x in v) and len(v) <= 4: return '{' + ', '.join(lua(x) for x in v) + '}'
        return '{\n' + ''.join(pad + lua(x, ind+1) + ',\n' for x in v) + '\t'*ind + '}'
    if isinstance(v, dict):
        items = [(k, x) for k, x in v.items() if x is not None]
        def key(k): return k if ident.match(k) and k not in KW else '[%s]' % json.dumps(k)
        return '{\n' + ''.join(pad + key(k) + ' = ' + lua(x, ind+1) + ',\n' for k, x in items) + '\t'*ind + '}'
for sid, sp in d['species'].items():
    (OUT / f'{sid}.luau').write_text('--!strict\n-- Generated from creature_spec.json. Do not edit by hand.\nlocal species: any = ' + lua(sp) + '\nreturn species\n', encoding='utf-8', newline='\n')
meta = {k: v for k, v in d.items() if k not in ('species',)}
(OUT / 'Meta.luau').write_text('--!strict\n-- Generated from creature_spec.json. Do not edit by hand.\nlocal meta: any = ' + lua(meta) + '\nreturn meta\n', encoding='utf-8', newline='\n')
print({f: os.path.getsize(f'{OUT}/{f}')//1024 for f in os.listdir(OUT)})
