# Changelog

## 0.8.2 — Expanded original isometric world
- Restored the original Canvas-based game as the launcher; movement, camera, character sprites, animations, HUD and flashlight remain on the existing implementation.
- Expanded the scene from one building to four pseudo-3D buildings, with different sizes and rotations.
- Added gabled roofs, shaded wall faces, masonry lines, doors and windows, all depth-sorted with the original character and world objects.
- Added rotated building-wall collision while retaining the existing tree collision.
- Added soft radial-gradient shadows under buildings, trees, rocks and the player to create blurred shadow edges without switching rendering engines.

## 0.8.1 — Four-wall building
- Added a rectangular building to the game world near the starting area.
- Implemented four individually depth-sorted wall faces so camera rotation and player occlusion work per wall.
- Added wall outlines and subtle masonry courses for visual readability.
- Added collision along all four exterior walls to prevent walking through the structure.

## 0.8.0
- Baseline project supplied by the user.

## Build pipeline
- Updated GitHub Actions to build the checked-in Android project directly, without requiring the removed source archive.
