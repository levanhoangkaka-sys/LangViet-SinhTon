#!/usr/bin/env python3
"""Make a small native audio bank from verified, redistributable recordings.

Usage: python3 game_tools/prepare_audio.py COLLECTION_ROOT ART_ROOT
Requires free ffmpeg. No network, synthesis, or paid service is used.
"""
import array
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys
import wave

RATE = 44100
collection, art = map(lambda value: Path(value).resolve(), sys.argv[1:3])
output = art / "Audio"
output.mkdir(parents=True, exist_ok=True)
records = json.loads((collection / "00_docs/downloads.json").read_text())
sources = json.loads((collection / "00_docs/sources.json").read_text())
by_path = {record["path"]: record for record in records}
report, groups, credits = [], {}, set()


def decode(relative, maximum=None):
    path = collection / relative
    record = by_path.get(relative)
    if not record or not path.is_file():
        raise ValueError("Missing recorded source or provenance: " + relative)
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != record["sha256"]:
        raise ValueError("Source checksum mismatch: " + relative)
    source = sources[record["sourceId"]]
    if source["license"] != "CC0-1.0":
        raise ValueError("Audio source is not the expected CC0 grant")
    credits.add(source["author"] + " — " + source["source"] + " — CC0 1.0")
    command = ["ffmpeg", "-v", "error", "-nostdin", "-i", str(path)]
    if maximum is not None:
        command += ["-t", str(maximum)]
    command += ["-vn", "-ac", "1", "-ar", str(RATE), "-f", "s16le", "pipe:1"]
    pcm = array.array("h", subprocess.check_output(command))
    if sys.byteorder != "little":
        pcm.byteswap()
    if not pcm or max(map(abs, pcm)) < 30:
        raise ValueError("Empty or inaudible recorded source: " + relative)
    return pcm, record


def soften(pcm, fade_in=0.003, fade_out=0.035):
    for index in range(min(len(pcm), int(fade_in * RATE))):
        pcm[index] = int(pcm[index] * index / max(1, fade_in * RATE))
    end = min(len(pcm), int(fade_out * RATE))
    for index in range(end):
        pcm[len(pcm) - end + index] = int(pcm[len(pcm) - end + index] * (1 - index / max(1, end)))
    return pcm


def save(group, filename, pcm, inputs, transform):
    if not pcm or not (0.02 <= len(pcm) / RATE <= 35):
        raise ValueError("Unexpected output duration: " + filename)
    peak = max(map(abs, pcm))
    gain = min(2.0, 0.78 * 32767 / max(1, peak))
    pcm = array.array("h", (max(-32768, min(32767, int(value * gain))) for value in pcm))
    path = output / filename
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        encoded = array.array("h", pcm)
        if sys.byteorder != "little":
            encoded.byteswap()
        wav.writeframes(encoded.tobytes())
    with wave.open(str(path), "rb") as wav:
        assert wav.getnchannels() == 1 and wav.getsampwidth() == 2 and wav.getframerate() == RATE
        assert wav.getnframes() == len(pcm)
    groups.setdefault(group, []).append(filename)
    report.append({"file": filename, "duration_s": len(pcm) / RATE, "source_paths": inputs,
                   "conversion": transform, "peak_after_gain": max(map(abs, pcm)),
                   "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})


def shot(group, filename, source):
    pcm, _ = decode(source)
    # The source takes include pre-roll and tails. Keep one strong attack and its
    # recorded decay, rather than starting a several-second recording per bullet.
    strongest = max(range(len(pcm)), key=lambda index: abs(pcm[index]))
    start = max(0, strongest - int(0.018 * RATE))
    end = min(len(pcm), start + int(1.15 * RATE))
    clip = soften(pcm[start:end])
    save(group, filename, clip, [source], {"kind": "single recorded transient crop", "start_s": start / RATE,
                                         "mono_rate": RATE, "original_duration_s": len(pcm) / RATE})


base = "08_audio/weapons/Prepared SFX Library/"
for group, entries in {
    "rifle": [("rifle0.wav", "AR-15/D_24P.wav"), ("rifle1.wav", "AK-47/C_29P.wav")],
    "smg": [("smg0.wav", "Carl Gustav M45/G_24P.wav")],
    "pistol": [("pistol0.wav", "Bersa/F_41P.wav"), ("pistol1.wav", "Ruger Mark III/R_30P.wav")],
    "shotgun": [("shotgun0.wav", "Mossberg/N_30P.wav"), ("shotgun1.wav", "Nova/O_17P.wav")],
    "sniper": [("sniper0.wav", "Savage 10 .300 Blackout/T_17P.wav")],
}.items():
    for filename, relative in entries:
        shot(group, filename, base + relative)

for group, filename, relative in [
    ("pickup", "pickup0.wav", "08_audio/interface/confirmation_001.ogg"),
    ("hit", "hit0.wav", "08_audio/footsteps_impacts/impactSoft_medium_000.ogg"),
    ("interface", "interface0.wav", "08_audio/interface/click_001.ogg"),
]:
    pcm, _ = decode(relative)
    save(group, filename, soften(pcm), [relative], "decoded to mono PCM16 WAV; bounded gain and edge fades")

for index in range(3):
    relative = "08_audio/footsteps_impacts/footstep_grass_00" + str(index) + ".ogg"
    pcm, _ = decode(relative)
    save("footsteps", "step" + str(index) + ".wav", soften(pcm), [relative],
         "actual grass-footstep recording; default surface cue, not surface-aware")

# An authored reload cue assembled from recorded metal foley. This is explicitly
# not labelled as a recording of the exact fictional weapon's reload mechanism.
reload_sources = ["08_audio/footsteps_impacts/impactMetal_light_000.ogg",
                  "08_audio/footsteps_impacts/impactMetal_light_002.ogg",
                  "08_audio/interface/click_002.ogg"]
reload_pcm = array.array("h", [0]) * int(1.5 * RATE)
for relative, offset, gain in zip(reload_sources, [0.02, 0.54, 1.12], [0.65, 0.55, 0.9]):
    pcm, _ = decode(relative)
    pcm = soften(pcm[:int(0.32 * RATE)])
    start = int(offset * RATE)
    for index, value in enumerate(pcm):
        if start + index < len(reload_pcm):
            reload_pcm[start + index] = max(-32768, min(32767, reload_pcm[start + index] + int(value * gain)))
save("reload", "reload0.wav", soften(reload_pcm), reload_sources,
     "three recorded metal/interface foley cues layered at 0.02, 0.54 and 1.12 seconds; generic reload cue")

relative = "08_audio/environment/Forest_Ambience.mp3"
pcm, _ = decode(relative, maximum=30)
save("ambient", "ambient0.wav", soften(pcm, 0.08, 0.08), [relative],
     "first up-to-30 seconds of licensed forest ambience; mono conversion and edge fades for quiet background loop")

if not all(groups.get(key) for key in ["rifle", "smg", "pistol", "shotgun", "sniper", "footsteps", "reload", "pickup", "hit", "ambient"]):
    raise RuntimeError("Required actual audio family missing")
(output / "catalog.json").write_text(json.dumps({"version": 1, "groups": groups}, indent=2))
(output / "conversion_report.json").write_text(json.dumps(report, indent=2))
(output / "CREDITS.txt").write_text("\n".join(sorted(credits)) + "\nConversions are described in conversion_report.json. "
                                   "Reload is assembled recorded foley; footsteps use a default grass surface cue.\n")
manifest = {path.name: {"bytes": path.stat().st_size, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
            for path in sorted(output.iterdir()) if path.is_file() and path.name != "manifest.json"}
(output / "manifest.json").write_text(json.dumps(manifest, indent=2))
print("RECORDED_AUDIO_DONE", len(report), "clips", sum(item["bytes"] for item in manifest.values()), "bytes")
