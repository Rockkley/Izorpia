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

