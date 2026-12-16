"""Repack GLBs with shared external 512px textures; no duplicated PBR maps in RAM."""
from pathlib import Path
from PIL import Image
import hashlib,io,json,struct

ROOT=Path(__file__).resolve().parents[1]/'game/assets/kits/archipelago'
for path in ROOT.glob('*.glb'):
    raw=path.read_bytes();size=struct.unpack_from('<I',raw,12)[0]
    doc=json.loads(raw[20:20+size]);start=28+size;blob=raw[start:]
    images={im['bufferView']:im for im in doc.get('images',[]) if 'bufferView' in im}
    data=bytearray()
    for i,view in enumerate(doc.get('bufferViews',[])):
        payload=blob[view.get('byteOffset',0):view.get('byteOffset',0)+view['byteLength']]
        if i in images:
            im=Image.open(io.BytesIO(payload)).convert('RGB');im.thumbnail((512,512))
            buf=io.BytesIO();im.save(buf,format='PNG',optimize=True)
            payload=buf.getvalue();name='pbr_'+hashlib.sha256(payload).hexdigest()[:16]+'.png'
            (ROOT/name).write_bytes(payload)
            images[i].pop('bufferView');images[i].pop('mimeType',None);images[i]['uri']=name;images[i]['name']=Path(name).stem
            # Unreferenced buffer views may remain; retain a small valid placeholder.
            payload=b'\0\0\0\0'
        while len(data)%4:data.append(0)
        view['byteOffset']=len(data);view['byteLength']=len(payload);data.extend(payload)
    while len(data)%4:data.append(0)
    doc['buffers'][0]['byteLength']=len(data)
    for im in doc.get('images',[]):
        if 'uri' in im: im['name']=Path(im['uri']).stem
    for m in doc.get('materials',[]):
        if m.get('name')=='Weathered oak': m['pbrMetallicRoughness']['baseColorFactor']=[.32,.22,.14,1]
    meta=json.dumps(doc,separators=(',',':')).encode()
    while len(meta)%4:meta+=b' '
    result=struct.pack('<III',0x46546c67,2,28+len(meta)+len(data))+struct.pack('<II',len(meta),0x4e4f534a)+meta+struct.pack('<II',len(data),0x004e4942)+data
    path.write_bytes(result)
    print(path.name,len(result),flush=True)

# Reproduce the terrain microdetail from the same CC0 source.
from PIL import ImageOps
# ROOT is game/assets/kits/archipelago; repository is four parents up.
source=ROOT.parents[3]/'data/textures/leafy_grass'
if source.exists():
    detail=ImageOps.autocontrast(Image.open(source/'diff.jpg').convert('L'))
    detail=detail.point(lambda x:195+x*60/255).convert('RGB')
    detail.thumbnail((512,512));detail.save(ROOT/'ground_detail.png')
    normal=Image.open(source/'nor.jpg');normal.thumbnail((512,512));normal.save(ROOT/'ground_normal.png')
