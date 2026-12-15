# iOS 0.2.1 launch stability repair

Inspection of the shipped 0.2 IPA found the embedded GLTFKit2 dynamic framework and a dependency using @rpath, but the executable's LC_RPATH only included /usr/lib/swift. Add @executable_path/Frameworks to the target runpaths and assert it in CI. This is a concrete packaging fault, not a confirmed diagnosis of the user's individual crash without a device report.

Reduce memory peaks: load GLTF data serially; keep 2K diffuse maps and bundled source textures; downsample normal/roughness to 1K at runtime. Keep 24 simulated fighters, with at most four nearby animated HD bot actors and one HD player. Distant bots use simpler LODs. Use a start screen, 30 FPS initial target, and reset the old battle before creating a new one. Simulator/device launch still needs verification. The binary must be signed including its embedded framework by a legitimate signer.
