## 1.0.0-prototype — safe open-road spawn and collision-ready startup

- Moved the initial player position from (0, 0.1, 0), which is inside the church hall and its full-volume StaticBody3D collider, to the open road junction at (18, 1.15, 18).
- Updated the automatic fall/edge recovery destination to the same safe junction.
- After generating the terrain collider and all world structures, the controller waits two physics frames before enabling the player body. The spawn transform and zero velocity are re-applied after the physics server has registered static colliders.
- Reset physics interpolation on spawn and recovery to prevent stale transforms or interpolation from displaying the player at the previous, fallen location.
- Preserved the MultiMesh instancing path, city geometry, lighting, textures, shadows and player physics dimensions.
- Android prototype version 1.0.0 (version code 21).
- Validation: script parsing, headless startup and APK export; confirm on device that the character appears on the open crossing and remains grounded.

