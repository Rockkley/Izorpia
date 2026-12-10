# Changelog

## 0.2.0-prototype — 2026-12-10

- Restored the legacy idle, walk, run, facing-toggle and turn animation selection.
- Matched reverse-facing 45-degree and 180-degree control direction to the legacy behavior.
- Animated camera yaw with the same easing and idle-turn delay as the legacy controller.
- Increased player screen size by adjusting orthographic camera framing.
- Added AtlasTexture-based sprite regions to avoid creating a separate texture for each frame.
- Added material caching and spatially chunked static-mesh batching.
- Reduced mobile shadow/light cost and fixed flashlight HUD double toggling.
- Added a dynamic compass and a headless scene-start CI smoke test.
