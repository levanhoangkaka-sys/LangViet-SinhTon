# Third-party art and libraries
* Environment textures and sky: [Poly Haven](https://polyhaven.com/), CC0 1.0. Powered by Poly Haven. Asset IDs are recorded in scripts/prepare_real_art.py.
* Characters: [Ara 3D Gen](https://github.com/olatunde85/3d-gen), version 0.28.0, MIT generator; MakeHuman CC0 character data. Motion data from the CMU Graphics Lab Motion Capture Database, funded by NSF EIA-0196217. The database permits use in commercial products but not standalone resale of its motion data. Generated character models are used as part of this game.
* [GLTFKit2](https://github.com/warrenm/GLTFKit2), v0.5.15: MIT (Warren Moore). License and dependency notices are included via the release framework and the CI asset preparation.
No PUBG assets, proprietary game code, logos, or brand identity are included. 

## v0.6 native resources

* Weapon, medical, backpack and selected furniture meshes: tevy, CC0 1.0, https://tevy.dev/docs . Geometry is converted to the game's coordinate system; KTX2 images are decoded to bounded RGBA PNG files.
* Rifle scope: vinish.dev, Creative Commons Attribution 4.0, https://vinish.dev/free-3d-models/ammo-scopes-and-attachments . The model's coordinates and textures are converted for the native renderer. License: https://creativecommons.org/licenses/by/4.0/ . Credit is visible in Settings and preserved in `Art/CombatModels/CREDITS.txt`.
* Recorded audio: Kenney; TinyWorlds; domasx2; Ben Jaszczak, Brian Nelson, Kevin Heras and Matthew Nanney, CC0. Exact selected files, upstream pages, hashes and conversion details are retained in `Art/Audio/CREDITS.txt` and its conversion report.
* Conversion tools run during builds: glTF Transform 4.5.1, meshoptimizer, Sharp, gl-matrix, KTX-Software 4.4.2 and FFmpeg. Exact Node dependencies are locked in `game_tools/package-lock.json`. These tools are not runtime dependencies of the installed game.
