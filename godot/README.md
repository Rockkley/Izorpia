# Izorpia RPG — Godot 4 migration prototype

This directory is a separate Godot 4 Vulkan/mobile-renderer prototype. The Android package ID is intentionally different so the prototype can be installed alongside the current APK. The original Android/Canvas project remains intact while the new engine is evaluated.

## Current prototype scope
- Procedural 3D village, roads, buildings, trees and street lamps.
- Perspective-correct 3D depth, orthographic isometric camera and smooth follow.
- Directional sunlight with cascaded shadows; point lights and a player flashlight.
- CharacterBody3D movement, collision and procedural walk/run animation.
- Touch controls for forward/back, run, camera rotation, 180-degree turn and flashlight.

## Build
Open this folder in Godot 4.4 or newer. The Android export preset is named **Android**. The renderer is the Godot Mobile renderer (Vulkan) rather than the previous custom GLES renderer.

This is a migration prototype, not a replacement of the existing production APK yet. Gameplay and visual parity must be checked on the target TECNO device before switching the main release workflow.
