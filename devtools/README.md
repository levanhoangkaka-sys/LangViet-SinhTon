# Làng Việt — game-art development tools

This independent Linux workflow does not change the Swift/SceneKit iOS v0.2 target, trigger its workflow, or change signing. It installs open-source tools on an ephemeral GitHub runner and exports a reusable starter environment kit. It does not imply the assets have been integrated into the IPA.

* Blender: headless modelling and GLB export (Ubuntu package).
* glTF Transform 4.5.1 + Khronos validator 2.0.0-dev.3.10: deduplication, pruning, inspection and validation. Deliberately avoid Draco/KTX2 compression until the iOS importer has been tested.
* Godot 4.7.2: separate compatibility probe, not an engine migration. Verify the official archive checksum before execution.
* Python: manifest, triangle counts, hashes, budget reporting.
* Poly Haven CC0 and Ara/MakeHuman: already configured in the iOS HD pipeline. See THIRD_PARTY.md.

Run Actions > Game art toolchain (Linux). The downloadable art kit contains modular Vietnamese village gate, terracotta roof, bamboo and rice assets plus QA reports. These are procedural geometry prototypes with PBR material parameters, not photogrammetry or finished AAA environment art. Next: replace or enhance them with UV-mapped photo textures, mesh LODs, collision and measured in-engine screenshots. Godot on Linux cannot directly create a signed iOS IPA; final iOS builds still require macOS/Xcode.
