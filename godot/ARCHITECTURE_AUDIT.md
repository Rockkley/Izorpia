# Repository architecture audit — 1.11.2

## Scope and repository shape

The repository contains two Android implementations that share historical assets but not a runtime:

- `game/`: the legacy Android application, implemented in Java under `game/src/main/java/com/codex/isogrind/`.
- `godot/`: the separate Godot 4.4.1 mobile prototype, with its own project, scenes, scripts, export preset and headless tests.
- `.github/workflows/`: separate legacy Android and Godot build/verification workflows.

The active Godot scene, `godot/scenes/main.tscn`, is intentionally small: a root world node and a player node. Almost the entire city is assembled procedurally at runtime.

A concrete cross-project dependency remains: `.github/workflows/godot-android.yml` copies 14 character sprite sheets from `game/src/main/assets/characters/` into the Godot project during CI. This currently works, but it means the Godot project is not a self-contained source tree and its build depends on the legacy project's asset layout.

## Main findings

| Priority | Area | Finding | Consequence |
|---|---|---|---|
| Critical | `world.gd` | Initially 3,465 lines / 104 functions. After extracting the generation builders it is 1501 lines; generation algorithms now live in focused modules. remaining world generation and bootstrap responsibilities are still large. | A change in one subsystem could affect unrelated gameplay systems. |
| High | `player.gd` | 661 lines; movement, frame extraction, animation state, sprite presentation, shadow proxy and flashlight aiming live together. | Animation fixes can accidentally alter locomotion or light placement. |
| High | `hud.gd` | 676 lines; builds every control and calls concrete `WorldController` and `PlayerController` methods directly. | UI and world implementation are coupled; replacing either side becomes expensive. |
| High | Runtime smoke test | The test reads internal fields and calls private methods by string. | Renaming or moving implementation details requires broad test edits; some checks validate structure rather than rendered output. |
| Medium | Diagnostics | The logger stores a generic `Node` reference and queries the world dynamically. | Diagnostic collection knows about the world controller's runtime API. |
| Medium | Build pipeline | Godot copies player source images from the legacy `game/` project during CI. | Asset layout changes in the legacy project can break the Godot build. |
| Medium | Documentation | The root README describes the legacy Android build, while the Godot prototype has a separate README. | New contributors can confuse which app and workflow are the active target. |

## Fixes applied in 1.11.2

### Surface materials

The previous generic material factory defaulted every material to toon diffuse and disabled specular. Asphalt then overrode those defaults manually, but sidewalk, curb, lane markings and zebra stripes did not. Those surfaces therefore lacked the same smooth response to flashlight and lamp highlights.

Surface texture generation and surface-material caches now live in `WorldSurfaceLibrary` (`world_surface_library.gd`). It does not reference `WorldController`. A named light-receiver profile is applied explicitly to asphalt, sidewalks, curbs, lane markings and crosswalks. Profile parameters are available through `get_surface_lighting_report()` and checked by the runtime smoke test.

The generic stylized material remains non-specular for unrelated props and buildings. This is deliberate: a global material-default change would have changed the entire art direction.

### Distant city

The original distant city used five fixed-color, unshaded MultiMesh batches. Its building and tree colors did not receive day/night updates, even though the sky and local street lights did.

The panorama now lives in `DistantCityPanorama` (`distant_city_panorama.gd`). It owns its 360-degree buildings, roof batches, windows, tree line and a separate rolling-hill layer. Its palette is intentionally richer in daylight; a dedicated shader darkens the landscape at dusk/night, and designated window instances gain warm emission. The component receives only player-follow and day/night values, not a reference to the world controller.

### Camera rig

Camera creation, orbit interpolation, movement-aware following, pitch, height and perspective are now owned by `WorldCameraRig` (`world_camera_rig.gd`). It receives a typed player reference and has no dependency on `WorldController`. The world controller retains a small forwarding API for the HUD, while post-processing attaches to the camera instance exposed by the rig.

### World interaction service

Target registration, nearest-facing-target detection, highlight visibility and action dispatch now live in `WorldInteractionService` (`world_interaction_service.gd`). It owns its indicator material/mesh and emits availability/message signals. The world controller no longer scans interaction targets or contains the action switch; HUD notification is wired at setup through signal connections.

### Static geometry and LOD

Registration, material/chunk grouping, near-field merge, deferred distant merge and mesh LOD generation now live in `StaticGeometryBatcher` (`static_geometry_batcher.gd`). It receives a player reference and emits progress/diagnostic signals; it has no reference to `WorldController`. The world builder registers new static meshes through one explicit method.

### Day/night and local lighting

Clock progression, sunlight, ambient transition, street-light activation, accent lights, window/sign emission, traffic-signal phases and player local fill now live in `WorldDayNightCycle` (`world_day_night_cycle.gd`). It is configured with explicit references and does not call back into `WorldController`.

The world controller retains a small public compatibility surface for the HUD and existing tests, but it no longer implements the lighting calculations or camera mathematics itself.

### Architecture guardrails

The runtime smoke test now checks that the panorama, surface library, day/night cycle, camera rig, interaction service and static batcher do not reference `WorldController` or use a dynamic `world.call(...)` back-channel. It verifies that the batcher is active and places a 3,100-line ceiling on `world.gd`; the controller was reduced to 1,501 lines by PR16's generation extraction.

## Remaining architecture debt

This is a substantial first refactoring pass, not a claim that every god object has been eliminated.

1. **Spatial generation is now chunk-owned.** PR17 moves terrain, houses, trees, street furniture and local lighting to deterministic per-chunk builders. Landmark construction still uses small explicit Callable ports from the composition root; a future boundary-only refactor can remove those ports without changing the runtime chunk contract.
2. **Player movement and presentation remain combined.** A dedicated animation/presentation controller should consume movement/facing state and own sprite-sheet loading, frame selection and flashlight visual anchoring.
3. **HUD still depends on concrete game classes.** Replace direct implementation calls with a small command/signal contract. Keep UI construction separate from input routing and touch layout.
4. **Diagnostics should consume a typed snapshot/provider contract.** The logger should not need an arbitrary world node or dynamic method name.
5. **Tests should move away from private implementation details.** Add public read-only diagnostics for the stable behaviors under test. Keep a smaller number of scene-level integration tests for actual end-to-end wiring.
6. **Character assets should become a deliberate shared asset package or be vendored into the Godot project.** Avoid a CI copy from another app's source tree.
7. **Clarify repository entry points.** Root README should explain the two projects and point to the Godot README/workflow when that is the intended target.

## Refactoring policy

Do not split a large script by merely moving functions into another file while passing the entire `WorldController` as an owner. That preserves the same coupling with a different filename. Extracted components should receive the smallest set of typed references or immutable configuration they need, own their own state, and communicate through explicit methods or signals.

Refactor one subsystem at a time. After each extraction, run editor parsing, headless scene smoke tests and Android export. Visual rendering, lighting blend, thermal behaviour and sustained FPS still require a handset check; headless CI cannot certify those properties.


## 2026-12-13 — Deterministic world-generation boundaries

- `WorldGenerationPlan` owns pure deterministic road-segment, city-block, house-index, tree, streetlamp and coordinate-seed calculations. It does not reference the scene tree or the world composition root.
- `WorldGenerationContext` provides typed access only to the scene root, surface library, static batcher, interaction service and loading-progress callback. It owns mesh/material registration, primitive reuse and generation metrics.
- `TerrainBuilder`, `CityBlockBuilder`, `WorldBuildingFactory`, `VegetationBuilder`, `StreetFurnitureBuilder` and `StreetLightingBuilder` own their corresponding construction responsibilities.
- Landmark creation remains behind explicit `Callable` ports supplied by the composition root. Builders do not hold a controller reference or use a dynamic world back-channel.
- The composition root retains forwarding methods for existing scene/HUD contracts while the extracted modules own the spatial algorithms and geometry caches.



## 2026-12-14 — Direct spatial chunk generation

- Replaced full-world scene construction followed by serialization with a generator that creates only requested 72 m cells. A camera-frustum check and player safety radius decide which cells are loaded; remote cells have no scene nodes until requested.
- The 36-cell city grid is derived from a pure coordinate plan. Residential house indices remain globally stable, while each individual house is assigned by its own position rather than the parent block centre to avoid omissions/duplicates at chunk boundaries.
- The generator uses an identity chunk root and a narrow typed context, runs the local terrain/city/vegetation/furniture/lighting builders, then batches only that chunk's static mesh registry before handing the PackedScene to the streamer.
- A single global ground collision shape and the boundary walls remain active. Rendered ground, road strips, sidewalks, curbs, markings and crosswalks are clipped/owned by individual cells.
- Static lamp poles and traffic housings are now merged per chunk/material. Dynamic signal lenses and actual OmniLight nodes remain individual runtime objects. Semantic groups are propagated to the merged batches.
- Residential exterior wall faces use outward winding and single-sided back-face culling; no interior room/floor/ceiling geometry is generated. Roof geometry is checked across flat, shed and pitched styles.
- Android startup no longer instantiates a second copy of a just-saved chunk to verify the cache. Headless CI continues to verify every saved PackedScene. Cache format is versioned under user://world_chunks/v17.
- This is a structural performance improvement, not a measured FPS claim. Real-device sustained frame time, memory, thermal and camera-turn behaviour are measured separately in PR18.
