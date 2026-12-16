# Native combat assets and recorded audio

These offline tools convert the verified free asset collection into the binary
format loaded by `RealArt.swift` and the WAV bank loaded by `Sound.swift`.
The output has `CombatModels/` and `Audio/` at its top level, ready to overlay
`LangViet/Art/`. Source meshes and recordings are never parsed during gameplay.

Use Node 22 or newer, Python 3, free ffmpeg, and KTX-Software 4.4.2. Install the
locked Node dependencies beside the converter:

```sh
npm ci --prefix game_tools --no-audit --no-fund
node game_tools/convert_combat.mjs COLLECTION_ROOT .build/native-art
python3 game_tools/prepare_audio.py COLLECTION_ROOT .build/native-art
```

`COLLECTION_ROOT` is the extracted directory containing `00_docs/`, `04_weapons/`
and `08_audio/`. The release ZIP is `assets-20261216-r3` from the project GitHub
repository, with SHA-256:

```text
00a5ce863a7cf980597d5751c99338fd6796b34af075feba228adcb54026d55e
```

The KTX executable may be installed on PATH or passed as `KTX_EXECUTABLE`.
For the official Linux package, its SHA-256 is:

```text
ca635ed489d8bf54fac8d7687056c651193de0740830a7738cc034adc63e3027
```

The converter verifies each source file against the collection's hash and
license records. It decodes meshopt and KTX2, takes the original LOD1 where
available, preserves PBR channels, limits textures to 1024 pixels, and emits
explicit RGBA PNGs for the safe linear Metal upload path. The 11 selected models
are three weapon models, ammo, medkit, backpack, scope, sofa, table, rock and
bamboo. Six gameplay weapons currently share the three weapon models; this
does not claim six distinct weapon meshes.

The 16 mono 44.1 kHz PCM16 clips include eight actual firearm samples, three
grass footsteps, recorded interface/impact cues, a generic reload assembled
from recorded foley, and 30 seconds of forest ambience. Footsteps currently use
one default surface. The ambience has fades at its edges, rather than a seamless
crossfade. Vehicle sound and precise per-weapon reload recordings are not
included in this runtime bank.

Each output directory contains a SHA-256 manifest, credits and a conversion
report with actual sources and transformations. The scope requires CC BY 4.0
attribution; the other selected source models and audio are CC0. Keep these
notices in game distributions and reproduce the scope credit in the game's
third-party notices. These converted resources do not include PUBG content.
