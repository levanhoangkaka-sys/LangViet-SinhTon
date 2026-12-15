"""Generate original, dependency-free temporary game assets for CI."""
from pathlib import Path
import math
import random
import struct
import wave
import zlib

root = Path(__file__).resolve().parent.parent / "LangViet"
rng = random.Random(1406)
rate = 22050
for name, duration in [("shot", .15), ("hit", .09), ("pickup", .19), ("reload", .23)]:
    path = root / (name + ".wav")
    if path.exists():
        continue
    samples = bytearray()
    for i in range(int(rate*duration)):
        t = i/rate
        if name == "shot":
            v = (rng.uniform(-1,1)*.65 + .35*math.sin(2*math.pi*(100*t-90*t*t))) * math.exp(-33*t)
        elif name == "hit":
            v = (.65*math.sin(2*math.pi*(180*t-600*t*t))+.35*rng.uniform(-1,1))*math.exp(-45*t)
        elif name == "pickup":
            v = .55*math.sin(2*math.pi*(660 if t<.09 else 990)*t)*math.sin(math.pi*t/duration)
        else:
            pulse = min(abs(t-.025), abs(t-.12), abs(t-.20))
            v = .65*rng.uniform(-1,1)*math.exp(-140*pulse)
        samples.extend(struct.pack("<h", int(28000*max(-1,min(1,v)))))
    with wave.open(str(path), "wb") as w:
        w.setparams((1,2,rate,0,"NONE","not compressed"))
        w.writeframes(samples)

icon = root / "Assets.xcassets/AppIcon.appiconset/Icon.png"
if not icon.exists():
    icon.parent.mkdir(parents=True, exist_ok=True)
    n=1024
    raw=bytearray()
    for y in range(n):
        raw.append(0)
        for x in range(n):
            if y<530:
                q=y/530
                col=(int(31+88*q),int(66+93*q),int(73+90*q))
            else:
                col=(51,87,42) if (y//66+x//145)%2 else (107,140,55)
            if (x-795)**2+(y-210)**2<92**2:
                col=(244,191,83)
            ridge=490-160*abs(math.sin(x/168))
            if ridge<y<535:
                col=(34,66,54)
            if 260<x<764 and 480<y<730:
                col=(207,175,113)
            if 195<x<829 and 480-210*(1-abs(x-512)/317)<y<500:
                col=(142,46,35)
            if 465<x<559 and 570<y<730:
                col=(52,43,35)
            if 320<x<400 and 570<y<640 or 625<x<705 and 570<y<640:
                col=(57,88,92)
            raw.extend(col)
    def chunk(name,data):
        return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data)&0xffffffff)
    icon.write_bytes(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",n,n,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(raw,9))+chunk(b"IEND",b""))
print("Assets prepared.")
