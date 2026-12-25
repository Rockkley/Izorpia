# Izorpia Blender asset pipeline

This source pipeline creates an editable Blender scene and mobile-oriented glTF 2.0 binary assets without changing the Android renderer.

## Outputs

- `Izorpia_Asset_Source.blend`: editable Blender project, separate environment and character collections, PBR materials, armature and NLA clips.
- `environment.glb`: twelve houses using the existing game's world positions and dimensions, crossing roads, sidewalks, eight street lamps, eight trees and roadside rocks.
- `character.glb`: rigged humanoid player with `Idle`, `Walk`, `Run` and `Turn_180` animations.
- `izorpia_scene.glb`: combined reference scene.
- `generated_manifest.json`: Blender version, object counts, GLB node/mesh counts and animation names.

Coordinates use metres, Z-up and -Y forward. The existing game's X/Z ground plane maps to Blender X/Y.

## Run

Install Blender 4.x with the glTF 2.0 exporter enabled, then:

```bash
blender --background --python blender/build_project.py -- --output-dir build/blender
```

The `Blender assets` GitHub Actions workflow installs Blender, executes the generator, validates the binary GLB containers and uploads all outputs as an artifact.

## Runtime boundary

The generated GLB files are not loaded by the shipped APK yet. The existing Java renderer and sprite fallback remain frozen in this PR. A later separately approved PR must implement GLB loading, scene integration and runtime animation selection.

## Android runtime verification

The asset workflow also installs the generated APK on an Android API 35 emulator and checks the runtime log for successful loading of both Blender GLB models. The APK artifact is published only after this smoke test passes.
