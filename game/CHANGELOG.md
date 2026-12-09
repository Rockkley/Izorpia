# Changelog

## 0.9.0 — OpenGL ES 2.0 isometric world prototype
- Added a dedicated OpenGL ES 2.0 renderer with a real 3D world, orthographic isometric camera and eight 45-degree camera orientations.
- Added three low-poly 3D buildings, including a main enterable building with pitched roof planes, camera-aware wall cutaway, doorway interaction, room floor, windows and furniture; secondary buildings have wall collision.
- Added directional 2D character atlas rendering on fixed crossed world-space planes; sprite direction is selected relative to camera yaw rather than billboard rotation.
- Separated character heading controls from camera orbit controls; camera rotates independently in both directions by 45-degree steps.
- Added collision checks for building walls, doorway state, interior furniture, trees and stones.
- Added low-poly environment props, paths and street lamps; retained the previous Canvas activity as a fallback source.

## 0.8.1 — Four-wall building
- Added a rectangular building to the game world near the starting area.
- Implemented four individually depth-sorted wall faces so camera rotation and player occlusion work per wall.
- Added wall outlines and subtle masonry courses for visual readability.
- Added collision along all four exterior walls to prevent walking through the structure.

## 0.8.0
- Baseline project supplied by the user.

## Build pipeline
- Updated GitHub Actions to build the checked-in Android project directly, without requiring the removed source archive.
