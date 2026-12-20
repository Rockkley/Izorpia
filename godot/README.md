# Izorpia RPG — Godot 4 migration prototype

This is a separate Godot 4.4.1 Mobile-renderer prototype. Its Android package ID is intentionally separate from the legacy application so both builds can be evaluated side by side. The legacy Android project remains unchanged.

## Current prototype scope

- Procedural 3D village, roads, houses, church, market, park, trees and street lamps.
- Original player sprite atlases from the legacy project, including idle, walk, run, 45-degree turn, 180-degree turn and forward/back-facing animations.
- Legacy touch controls: 45-degree camera turns, reverse-facing toggle, hold-to-walk, hold-to-run, 180-degree turn and flashlight. Multitouch is handled by dedicated TouchScreenButton hit areas so movement and rotation can be held simultaneously.
- Camera framing calibrated to the legacy sprite height; closer orthographic framing, smooth follow and the original forward/reverse screen anchors. Camera orbit counter-rotates against the player's heading so forward movement remains aligned with the back-facing walk/run atlases.
- CharacterBody3D movement and collision.

## Mobile performance

- Sprite frames use AtlasTexture regions instead of allocating an independent GPU texture for every frame. Every pose in a sheet shares one alpha-bounds canvas and stable anchor to prevent frame-to-frame sprite shifts.
- Static meshes are combined into material- and spatial-chunk batches, reducing scene draw calls while preserving coarse frustum culling.
- Materials are cached and shared by matching color/roughness/metalness settings.
- The directional light uses one orthogonal shadow map instead of four cascades. Street lights have no shadow maps; the flashlight does not cast shadows.

These changes are intended to reduce CPU submission overhead and GPU shadow work. Actual FPS and thermal behavior still need to be measured on the target Android device; a successful CI export does not prove a specific on-device frame rate.

## Architecture

- `player.gd`: player movement, facing state and animation selection.
- `world.gd`: procedural scene assembly, static batching, camera and global lighting.
- `hud.gd`: touch controls and compass display.

The Godot scripts are separated by runtime responsibility. `world.gd` is still the largest orchestration module; splitting world generation, camera rig and lighting into separate components is a sensible next refactor after visual parity is verified. The existing legacy Android renderer remains unchanged.

## Build and validation

Open this directory in Godot 4.4.1 or newer. The Android export preset is named **Android** and targets ARM64. CI performs editor/script validation, a headless scene-start smoke test and an Android APK export.

This is still a migration prototype, not a replacement for the production APK. Test controls, sprite orientation, collision and performance on-device before changing the main release workflow.

## 1.1.0 world material and interaction pass

- Surface atlas mapping is semantic: plaster, terracotta roof tile and grass; asphalt grain, paving slabs and canvas weave are generated as 64×64 periodic tiles.
- Roads, sidewalks, park paths, house walls, roofs and market cloth use isolated surface materials with texture-aware cache keys.
- The HUD includes an inspect action. Nearby targets in front of the player can trigger fountain, stall, bench, noticeboard and church feedback.
- See LEVEL_DESIGN.md for zone logic, a content plan, interaction matrix, NPC schedules, mobile budgets and playtest gates.

