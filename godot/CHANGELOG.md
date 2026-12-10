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

## 0.2.1-prototype — 2026-12-10

- Corrected camera orbit sign so heading changes preserve camera-relative forward/back movement and sprite orientation.
- Tightened camera framing again (orthographic size 12) and proportionally shortened camera offset.
- Increased primary control diameter from 84 to 110 reference pixels and widened spacing.
- Added native multitouch hit areas with TouchScreenButton; walk/run can remain held while a second finger turns the character/camera.
- Disabled mouse-from-touch emulation to prevent duplicate activation; retained mouse button support for desktop testing.
