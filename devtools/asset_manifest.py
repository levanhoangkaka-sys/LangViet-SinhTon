"""Check binary GLB header and gather geometry counts without a third-party Python dependency."""
import hashlib,json,struct,sys
from pathlib import Path
assets,reports=map(Path,sys.argv[1:3])
entries=[]
for file in sorted(assets.glob("*.glb")):
    data=file.read_bytes()
    magic,version,total=struct.unpack_from("<4sII",data)
    assert (magic,version,total)==(b"glTF",2,len(data)),file
    length,kind=struct.unpack_from("<I4s",data,12)
    assert kind==b"JSON" and length>0
    scene=json.loads(data[20:20+length])
    assert scene.get("meshes"),file
    access=scene["accessors"]
    tris=0
    for mesh in scene["meshes"]:
        for primitive in mesh["primitives"]:
            if primitive.get("mode",4)==4:
                n=access[primitive["indices"]]["count"] if "indices" in primitive else access[primitive["attributes"]["POSITION"]]["count"]
                tris+=n//3
    assert tris>0,file
    entries.append({"file":file.name,"bytes":len(data),"sha256":hashlib.sha256(data).hexdigest(),"triangles":tris,"meshes":len(scene["meshes"]),"materials":len(scene.get("materials",[]))})
assert len(entries)==4,entries
reports.mkdir(parents=True,exist_ok=True)
(reports/"manifest.json").write_text(json.dumps(entries,indent=2))
print(json.dumps(entries,indent=2))
