# PR17 — True spatial chunk generation

Baseline:
- Commit: `672d67f6d85b465d471a25d568a8e3445463ae2b`
- Tree: `d679fad3e7d2b133b80e1e20ac75da3ef85b1a12`
- CI: [run #351](https://github.com/Rockkley/Izorpia/actions/runs/49181672000)
- Baseline artifact: `Izorpia-Godot-prototype`, archive SHA-256 `e2e2351214cfa514cf3af792b4b459513a783aa87b5c7d44d5c2e7697fbfcfb2`

## Approved PR17 allowlist

- `.refactor/pr17/baseline-api.json`
- `.refactor/pr17/baseline-artifacts.json`
- `.refactor/pr17/baseline-manifest.json`
- `.refactor/pr17/baseline-tests.log`
- `.refactor/pr17/refactor-plan.md`
- `godot/scripts/world.gd`
- `godot/scripts/world_generation_context.gd`
- `godot/scripts/world_generation_plan.gd`
- `godot/scripts/terrain_builder.gd`
- `godot/scripts/city_block_builder.gd`
- `godot/scripts/building_factory.gd`
- `godot/scripts/vegetation_builder.gd`
- `godot/scripts/street_furniture_builder.gd`
- `godot/scripts/street_lighting_builder.gd`
- `godot/scripts/static_geometry_batcher.gd`
- `godot/scripts/world_chunk_builder.gd`
- `godot/scripts/world_chunk_streamer.gd`
- `godot/scripts/house_mesh_factory.gd`
- `godot/scripts/world_chunk_generator.gd`
- `godot/tests/runtime_scene_smoke.gd`
- `godot/tests/world_chunk_generation_smoke.gd`
- `godot/tests/house_shell_roof_smoke.gd`
- `.github/workflows/godot-android.yml`
- `godot/ARCHITECTURE_AUDIT.md`
- `godot/QUALITY_AUDIT.md`
- `godot/CHANGELOG.md`

## FROZEN files

The following 52 tracked paths are frozen. They must remain byte-for-byte / Git-blob identical to the baseline commit:
- `.github/workflows/android-apk.yml`
- `.github/workflows/verify-android.yml`
- `.refactor/baseline-api.json`
- `.refactor/baseline-artifacts.json`
- `.refactor/baseline-manifest.json`
- `.refactor/baseline-tests.log`
- `README.md`
- `build.gradle`
- `game/CHANGELOG.md`
- `game/README_BUILD.md`
- `game/build.gradle`
- `game/src/main/AndroidManifest.xml`
- `game/src/main/assets/characters/human_iso_walk_8dir.png`
- `game/src/main/assets/characters/run_away_24.png`
- `game/src/main/assets/characters/run_toward_24.png`
- `game/src/main/assets/characters/turn_180_12.png`
- `game/src/main/assets/characters/turn_back_run_12.png`
- `game/src/main/assets/characters/turn_back_walk_12.png`
- `game/src/main/assets/characters/turn_forward_run_12_alpha.png`
- `game/src/main/assets/characters/turn_forward_walk_12.png`
- `game/src/main/assets/characters/turn_run_12.png`
- `game/src/main/assets/characters/turn_run_toward_12.png`
- `game/src/main/assets/characters/turn_walk_12.png`
- `game/src/main/assets/characters/turn_walk_toward_12.png`
- `game/src/main/assets/characters/walk_away_24.png`
- `game/src/main/assets/characters/walk_toward_24.png`
- `game/src/main/java/com/codex/isogrind/IsometricGLSurfaceView.java`
- `game/src/main/java/com/codex/isogrind/MainActivity.java`
- `game/src/main/res/drawable/ic_launcher.xml`
- `game/src/main/res/values/strings.xml`
- `godot/LEVEL_DESIGN.md`
- `godot/README.md`
- `godot/assets/textures/world_surface_atlas.png`
- `godot/export_presets.cfg`
- `godot/project.godot`
- `godot/scenes/main.tscn`
- `godot/scripts/diagnostics.gd`
- `godot/scripts/distant_city_panorama.gd`
- `godot/scripts/hud.gd`
- `godot/scripts/player.gd`
- `godot/scripts/rain_screen_overlay.gd`
- `godot/scripts/world_camera_rig.gd`
- `godot/scripts/world_day_night_cycle.gd`
- `godot/scripts/world_interaction_service.gd`
- `godot/scripts/world_map_overlay.gd`
- `godot/scripts/world_surface_library.gd`
- `godot/scripts/world_weather_controller.gd`
- `godot/shaders/rain_effect.gdshader`
- `godot/tests/mesh_lod_smoke.gd`
- `godot/tests/world_generation_determinism_smoke.gd`
- `gradle.properties`
- `settings.gradle`

## Implementation status — 2026-12-14

The direct chunk-generation pipeline is implemented on the branch. The full-world build/serialize phase is no longer called by the startup path. Final acceptance remains blocked on the current CI/runtime/roof tests and Android ARM64 export. All changes stay inside the allowlist below.

## Scope objective

Replace the generate-whole-world → batch-whole-world → serialize-to-chunks pipeline with direct deterministic per-chunk generation. Preserve the established coordinate plan and spawn location. Generate global collision/boundary resources once; generate render geometry, houses, landmarks, trees, props, local lights, traffic signals and material batches in the owning chunk. Do not create remote chunk scene nodes at startup. Generate/cache chunks as they enter the requested view volume and release them on unload.

## Additional defect fixes inside this PR

- Verify and correct house shell face winding/culling so only exterior wall faces render. The exterior shell must be opaque and must not expose interior geometry or surfaces.
- Add per-roof-style regression checks for flat, shed and pitched roof geometry, normals, material/culling and batch propagation. Keep roof panels and gables in the owning chunk.
- Make static geometry batching chunk-local. No whole-world array of source MeshInstances may be retained after the chunk is batched.
- Keep collision geometry independent of render mesh batching and chunk unloading where it is global (ground and boundary); local building/prop collision stays within its chunk.
- Reuse imported textures and material resources where possible. Texture format conversion is not included unless lossless conversion can be shown to reduce runtime GPU memory or loading time. PNG→lossless WebP alone is a disk-size change, not a GPU-memory optimisation.

## Required verification

- Godot parser/editor validation.
- Existing mesh LOD smoke test.
- Runtime smoke confirms only camera-visible/safety-radius chunks are generated at startup on a normal renderer.
- Headless full-world smoke loads all cells, preserves map audit, 36 traffic lights, interactables, collision and stable layout.
- New tests verify chunk coordinates, border ownership/no duplicates, unload/reload determinism, roof styles and exterior-only shell metadata/geometry.
- Static batcher registry returns to zero after each chunk.
- No cache serialization failures.
- Android ARM64 debug export.
- Exact Git tree diff against baseline proves every FROZEN path unchanged.

## Deliberately excluded

- PR18 sustained real-device profiling and telemetry improvements.
- Asset format replacement or lossy VRAM compression changes.
- Renderer/framework/dependency changes.
- Gameplay redesign, HUD, player movement/animation and panorama changes.

## Baseline caveat

GitHub's tree API returns per-file Git blob SHA-1, not SHA-256. This session has no local Git working tree, so a local `git status` and tag could not be created. The immutable commit/tree IDs plus the recorded per-file Git blob hashes are the source of truth for frozen-file checks.


## PR17 implementation notes

- House roots carry the original global house_index so frontage props preserve their previous modulo placement distribution when houses are split across cells.
- A house is routed by its own world position, not the 72 m block anchor. This handles blocks whose centre lies exactly on a cell boundary.
- Only the three traffic lenses and actual live OmniLights remain individual. Static lamp poles and signal housings join per-chunk material batches; support group metadata is copied to their merged surface.
- Glow material caches are cleared between chunk builds so unloading one cell cannot remove a material still used by another cell from the day/night registry.
- The streetlamp MultiMesh is generated from the local cell's filtered lamp list; each chunk no longer receives all 224 ground-glow instances.
- Android startup skips the immediate duplicate PackedScene reload used by headless verification, preventing an avoidable temporary second copy of each chunk from increasing the startup memory peak.
- Source textures remain unchanged. Texture import policy and reasons are recorded in godot/QUALITY_AUDIT.md.
