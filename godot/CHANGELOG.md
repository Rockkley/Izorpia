## 0.9.0-prototype — fast static instancing and player recovery

- Replaced CPU-side vertex concatenation with spatially chunked MultiMesh instancing. Identical primitive meshes are canonicalized and reused, then grouped by mesh, material and 36 m chunk. The scene keeps the same source geometry, material overrides and shadow casting without rebuilding vertex arrays at startup.
- The expensive "Объединение моделей" stage is replaced by lightweight instance-group creation. The HUD reports group creation progress.
- Fixed player startup sequencing: the character's physics remains disabled while sprite sheets and terrain are being prepared. The world enables physics only after the terrain collider, models, camera and post-processing are ready. This prevents gravity from pulling the character down before the floor exists.
- Added recovery when the player falls below -4 m or leaves the playable 158 m boundary. Velocity and movement inputs are cleared and the character is returned to the original start area at y=1.15 m.
- Android prototype version 0.9.0 (version code 20).
- Validation target: GDScript parsing, headless scene start and Android export. Actual startup duration, MultiMesh visual equivalence and the fall-recovery path still require device testing.

## 0.8.0-prototype — progressive startup, reusable meshes and performance counter

- Moved player sprite-sheet decoding out of the child startup callback and into the staged world-loading sequence. Sprite atlases are processed row-by-row with frame yields.
- Added an on-screen loading overlay with phase text and progress. Terrain, lots, trees, lamps, signals and static batching yield between bounded groups rather than monopolizing a single startup frame.
- Added a live FPS and frame-time counter to the HUD. Values are smoothed and refreshed four times per second.
- Replaced thousands of separate box-mesh resources with one shared unit-box resource and per-instance scaling. Static batching receives the same dimensions and transforms.
- Traffic signals now reuse six emission materials for their two synchronized timing phases instead of constructing a new trio for every signal. Signal lens spheres are shared too.
- The world update loop remains paused until camera and post-processing setup is complete, avoiding access to partially initialized lighting and camera state.
- Existing town density, architecture, textures, point-light limits, shadows and chunk size are retained. No quality-reducing LOD or reduced lighting budget was added.
- Android prototype version 0.8.0 (version code 19).
- Validation target: script parsing, staged headless startup, APK export and cold-start/FPS review on the target phone. Device-specific performance is not yet measured.

