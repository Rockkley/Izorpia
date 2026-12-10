## 2026-12-10 — Closer camera, stable forward gait and urban streets (0.9.2)
- Increased the OpenGL camera's view scale by bringing the eye closer while preserving the approximate isometric elevation; removed lateral camera shake that could look like character jitter.
- Increased Canvas fallback tile scale to keep the same closer framing when OpenGL is unavailable, and removed horizontal screen-space camera sway.
- Stabilized the per-frame horizontal torso anchor across front-facing walk and run sprite sheets so arm silhouettes no longer pull the character sideways from frame to frame.
- Reworked the OpenGL character's arm and leg placement: limb offsets are now rotated from the player's local coordinate frame before rendering, so the gait remains aligned at every heading.
- Added concrete sidewalks and raised curb strips along the central crossroad.
- Added 3D benches, raised flower planters, public waste bins, wayfinding boards and selected shopfront fascia signs to the OpenGL scene.
- Added matching Canvas fallback sidewalk tiles and depth-sorted street-furniture artwork.
- Added collision footprints for benches, planters, waste bins and wayfinding signs in the shared player movement/collision model.
- Preserved existing controls, backward-facing animation sheets, flashlight behavior, solar day/night cycle and building collision geometry.
- Android build verification is run through the repository's GitHub Actions workflow after this commit.

## 2026-12-10 — OpenGL startup crash guard and Canvas fallback (0.9.1)
- Bumped the app version to 0.9.1 (versionCode 13) for the corrected install package.
- Reduced the EGL config request to a broadly supported 16-bit depth buffer without a stencil-buffer requirement.
- Wrapped GL renderer initialization and frame rendering in guarded error handling; shader/link/driver failures are logged and no longer escape the GL render callback.
- Added a runtime failure flag so the existing Canvas world renderer resumes automatically if OpenGL initialization or a later frame fails.
- Made the GLES 3.0 feature optional at install time, allowing compatible Android devices to install the app and use its Canvas fallback when GLES 3.0 is unavailable.
- Made the directional shadow framebuffer optional: if the depth-only target is incomplete, the scene continues with direct lighting and no shadow-map sampling.
- Validation: CI build and packaging required; actual startup on TECNO Camon 50 remains unverified until installed and launched on the device.

## 2026-12-09 — Cached village rendering, world-space light and sprite order correction

## 2026-12-10 — OpenGL ES 3.0 3D renderer migration
- Added a native Android `GLSurfaceView` renderer using OpenGL ES 3.0 and made it the primary world surface. The existing Canvas view remains as a transparent HUD and touch-control overlay; the previous isometric Canvas world pass is only a fallback if no GL surface is attached.
- Rebuilt the village as world-space 3D geometry: a continuous ground plane, physical road surfaces, rotated house volumes, gable ends, pitched roofs with overhangs, foundations, doors, multi-sided windows, porch awnings, chimneys, trees with trunks and layered crowns, low-poly rocks, and street lamps.
- Added generated tiled material textures for grass, dirt/cobblestone roads, plaster, brick, wood, roof shingles, stone, foliage, metal and glowing glass.
- Added a per-fragment Lambert lighting shader with interpolated surface normals, a time-of-day directional sun, eight attenuated warm lamp point lights, a directional flashlight cone, ambient night lighting, emissive windows/lanterns and distance fog.
- Added a depth-texture shadow framebuffer and a PCF-filtered directional shadow pass. The shadow camera follows the player and rotates with the solar direction, with a stable up-vector fallback when the sun is near zenith.
- Added a low-poly 3D player model with movement-frame-driven limb motion. Player position, heading, camera rotation, world-follow anchor, day clock and flashlight state are fed from the existing game update loop.
- Required OpenGL ES 3.0 in the manifest and bumped the Android app to version 0.9.0 (versionCode 12).
- Validation boundary: Android CI confirms Java/Android packaging only. Shader compilation on a device, depth-FBO completeness, actual GPU shadow quality, frame rate and touch/HUD composition still require on-device testing. This first migration uses a directional shadow map for sunlight; lamp and flashlight direct-light contributions do not yet have independent shadow maps.


## 2026-12-10 — Night rendering, depth sorting, camera sway and village materials
- Fixed the night-lighting order: removed the post-lighting opaque house redraw that was repainting roofs and walls at daytime brightness above the night mask. Houses now receive the same ambient darkness as the terrain, player and vegetation; street-lamp and flashlight bounce remain additive.
- Improved wall occlusion depth. Each facade is sorted using the nearer of its two ground-edge endpoints instead of only its midpoint, reducing cases where the player sprite is incorrectly drawn behind a nearby wall. The player depth anchor now includes the sprite's ground-contact offset.
- Added a subtle camera sway: very small continuous idle movement and a slightly stronger, movement-speed-dependent sway while walking or running. The sway is applied to world projection, so the scene layers remain aligned.
- Reworked the village footprint proportions: houses now have more varied widths, depths, heights and rotations. Roof silhouettes use several ridge-height, overhang and ridge-span profiles rather than one repeated shape.
- Expanded the pre-baked facade materials with distinct painted-board, brick-course, weathered-stucco and half-timber patterns. Added deterministic grass tufts and worn path marks to break up the flat ground tiles.
- Lighting and shadows still use the existing Android Canvas/isometric renderer: world-space sun direction, projected cast shadows, ambient night compositing, projected lamp pools and facing-aware facade bounce. This is improved 2.5D rendering, not a true 3D scene with a depth buffer, physically based materials or shadow maps; a real 3D migration remains a separate engine project.
- Refined player-versus-wall ordering further: when the hero overlaps a facade's horizontal span, the renderer samples the wall depth at the hero's screen X coordinate rather than treating the entire wall as if it were at its closest endpoint.
- Added subtle shingle-course and seam lines to the roof polygons to give roof surfaces visible material structure without introducing runtime bitmap allocations.
- Added a vertical-edge depth fallback for camera angles where an isometric wall edge projects to almost zero screen width; it resolves the wall/hero order at the hero's actual foot depth instead of using an unrelated endpoint.

- Validation pending: Android CI package build is required; in-device visual checks are still needed for camera feel, night brightness, facade/player occlusion, and performance in dense areas.

- Cached all 16 wall variants (four architectural styles × four facade sides) as small bitmaps. A visible wall is now rendered as a single affine bitmap draw instead of rebuilding its masonry lines, doors, window frames and panel outlines on every frame. This directly targets the extra Canvas workload inside the village.
- Pre-rendered the eight deterministic tree-art variants once; per-frame tree rendering now draws one cached sprite while keeping its directional ground shadow dynamic.
- Precomputed each building's rotation sine/cosine and four rotated footprint corners. Collision checks, culling, wall geometry and shadow projection reuse those values instead of repeatedly evaluating trigonometric functions.
- Corrected the sun model so horizontal azimuth and vertical elevation are independent. The same normalized world-space sun direction now drives cast-shadow direction, while elevation controls shadow length and surface illumination.
- Added directional diffuse shading from world-space face normals for house walls, roof slopes and gables. The lit side now changes with the sun rather than relying only on fixed wall/roof palettes.
- Added facing- and distance-aware warm light overlays for building walls from street lamps and the flashlight. Street-lamp and flashlight ground pools are now projected through the isometric world basis, so their shape follows the ground plane when the camera rotates.
- Inspected the walk/run sprite sheets and removed the alternating-row `BACK_VIEW_CYCLE` remap. Back-facing walk/run frames now use their actual row-major sheet order; the previous remap skipped the natural sequence and ended the loop on an intermediate pose.
- Validation boundary: this remains an Android Canvas renderer. The new per-surface shading and light overlays are a world-space approximation, not a full 3D renderer with mesh normals, depth-buffered point lights or shadow maps. A true 3D lighting pipeline still requires a staged OpenGL ES renderer migration.
- Device-side FPS, visual-lighting and animation playback checks remain pending; the Android CI build is the compile/package validation for this change.

## 2026-12-09 — Frame pacing, render profiling, varied houses and scene-based lighting
- Removed the fixed 24 ms delay after each frame and switched to Android vsync scheduling with `postInvalidateOnAnimation()`; the previous delay limited throughput to about 41.7 FPS before render time was added.
- Added a lightweight two-second frame sampler to Logcat (`IzorpiaPerf`) reporting observed FPS and CPU-side time spent in update, world drawing, lighting and HUD, plus visible tile/entity counts. These are UI-thread/Canvas submission timings, not GPU execution timings.
- Removed the secondary outline draw from grass tiles while retaining road outlines; cached UI typefaces and clock text; removed per-label text blur; replaced roof point arrays and per-wall color arrays with reusable/static data.
- Replaced the flashlight's full-screen offscreen `saveLayer` + `DST_OUT` cutout with a warm gradient cone using Screen blending, plus a soft projected ground bounce. This lights the rendered scene without allocating/compositing a full-screen mask layer every frame.
- Added eight street lamps at the main junction and residential connectors. They switch on gradually with nightfall and cast warm elliptical light pools onto the ground; nearby house windows glow at night.
- Added four explicit house styles with different facade palettes, window treatments, roof colors/pitches, a porch awning variant and a chimney silhouette.
- Widened the illustrated front doors from 17% to 36% of the facade width and increased their height to better match the player sprite.
- Added a reusable directional gradient for building cast shadows and solar-direction offsets for tree and rock contact shadows.
- Preserved the existing 3-minute day cycle, movement controls, collision model and sprite animation system.

## 2026-12-09 — Corrected cast shadows, smooth twilight, flashlight falloff and renderer workload
- Replaced the self-intersecting building-shadow extrusion polygon with the convex hull of the footprint and its sun-translated footprint. This produces a valid closed shadow silhouette for all sun directions.
- Moved building cast shadows to the ground pass before depth-sorted geometry, so walls, roofs, vegetation and the player render above them instead of being crossed by shadow polygons.
- Added a soft multi-pass edge to cast shadows and retained a compact contact shadow below each building.
- Removed the binary 06:00/18:00 visual switch. Daylight now transitions through a smooth solar-elevation curve, with continuous ambient darkness and continuously fading contact shadows.
- Replaced the flashlight's hard-edged cut-out with a distance/width alpha mask; the beam now fades at its sides and far end. Added a restrained warm spill along the same cone and reduced its width, length and movement sway.
- Added screen-space culling for ground tiles, trees, rocks and buildings before drawing.
- Cached deterministic tree/rock placement per world cell, avoided repeated path classification per tile, and reused depth-sorted entity objects across frames to reduce per-frame allocation and CPU work.
- Preserved the 3-minute day cycle, world layout, movement speeds, collision rules, sprite animation timing and controls.

## 2026-12-09 — Lighting model aligned with isoworld
- Reworked building cast shadows to extrude the rotated building footprint along the world-space vector opposite the moving sun, then project the resulting world geometry into the current camera. Camera rotation no longer changes the physical shadow direction or reach.
- Replaced the previous arbitrary screen-space shadow length with a solar-elevation model: shadows lengthen toward sunrise/sunset, shorten toward noon, and are clamped to a safe maximum near the horizon.
- Matched the isoworld solar phase convention: 06:00 sunrise, 12:00 highest sun, 18:00 sunset; the existing three-minute full day remains unchanged.
- Added a restrained daylight/twilight color and intensity pass. The existing night overlay and local flashlight remain separate, so the flashlight still reveals only its beam at night.
- Preserved contact shadows beneath trees, rocks and the player; no camera-relative directional offset was added to them.
- Note: Izorpia remains a Canvas renderer, so this ports the world-space sun/shadow model and lighting behavior rather than copying isoworld's OpenGL per-fragment normal shader.

## 2026-12-09 — Flashlight, grounded shadows, three-minute day and performance pass
- Replaced the flashlight's shader-based DST_OUT mask with a direct hardware-Canvas cutout pass. The beam is now cut from the night overlay using a solid paint, avoiding the fragile composed mask path; retained the hand glow.
- Reworked building cast-shadow length to use world-space building height and sun elevation, projecting only the direction through the active camera basis.
- Changed contact shadows to remain flat and centered under the object instead of rotating and offsetting them in screen space with camera changes.
- Shortened the complete 24-hour day/night cycle from six minutes to exactly three minutes (game clock advances by 8 in-game hours per real minute).
- Reduced the ground render radius and capped redraw cadence at approximately 40 FPS to lower per-frame tile/entity generation and sorting load.
- Kept movement, collision, camera controls, village geometry and sprite animation logic unchanged.

## 2026-12-09 — Ground-stable shadows, working flashlight and village rebuild
- Corrected directional shadow projection: the sun vector is transformed from world X/Z into the active isometric camera basis before drawing building, tree, rock and player shadows. Shadows therefore stay on the ground plane when the camera rotates.
- Connected the flashlight toggle to night rendering. When switched off, the night mask remains dark; when switched on, the cone and emitter glow reveal the scene. Day/night timing remains a six-minute full cycle with night from 18:00 to 06:00.
- Rebuilt the village layout with twelve buildings arranged in residential rows around a central crossroad, a north-south lane and two parallel residential streets. Updated path generation so roads remain clear of house footprints.
- Added roof overhangs and filled gable-end triangles, aligned to the ridge endpoints, to close rasterization gaps at roof/wall joins and roof ends.
- Preserved the existing Canvas renderer, controls, character movement and collision model.

## 2026-12-09 — Six-minute day cycle
- Increased in-game clock speed to four game hours per real minute, shortening one complete 24-hour day/night cycle from 24 real minutes to 6 real minutes. Daylight remains 06:00–18:00 and night remains 18:00–06:00.

## 2026-12-09 — Solid building bases and directional cast shadows
- Added a filled, outlined foundation polygon beneath each building so the ground footprint is fully closed rather than showing gaps between separately drawn wall faces.
- Replaced the soft oval building shadow with a projected footprint shadow polygon extruded away from the current sun direction; its length follows building height and sun elevation, with a subtle softened edge.

## 2026-12-09 — Reverse turn and day/night cycle
- Corrected the 180-degree turn animation direction in backward movement so the sprite turn direction matches the heading rotation.
- Removed the post-lighting player redraw: the player now remains under the same global darkness mask as the world and is revealed only where the flashlight cone cuts through the night mask.
- Added a continuous 24-minute in-game day, night darkness from 18:00 to 06:00, and a digital clock on the left side of the HUD.
- Changed the existing soft shadow direction for buildings, trees, rocks and the player to follow a sun vector that changes over the day; shadows fade at night.
- Flashlight no longer toggles global darkness; global darkness follows the time-of-day cycle and the flashlight only provides its local cone at night.

## 2026-12-09 — Lighting, building solidity and turn animation refinement
- Changed the 180-degree turn visual from four repeated side-turn cycles to exactly one directional side-turn cycle, synchronized with the 180-degree heading/camera rotation.
- Redrew the player above the flashlight darkness mask in both camera orientations and added a restrained local light glow, so the character remains illuminated by the flashlight in normal and backward modes.
- Increased all four building footprints and wall/roof heights substantially; retained varied rotations and architectural detailing.
- Changed building collision from thin perimeter walls to a sealed solid rotated footprint, preventing entry through door artwork, corners and diagonal approaches.
- Added directional building-footprint shadows and updated the existing player/tree/rock soft shadows from the projected flashlight direction. Shadow geometry reuses the existing radial shader and Canvas transforms to avoid a new full-screen pass.
- Kept movement controls, camera follow, sprite assets and world traversal unchanged.

## 2026-12-09 — Directional 180° turn animation and compass HUD
- Replaced the dedicated 180° turn-around sprite sequence with four consecutive 45° side-turn animation cycles in the selected direction; the last left/right turn direction is reused, with clockwise as the initial default.
- Removed transient direction-change and turn notifications; rotation controls no longer trigger the top-center message banner.
- Added a compact compass at the left side of the playfield. Its pointer follows the character's world-facing heading and updates continuously during rotation.
- Preserved flashlight notifications, movement, camera behavior, collision and existing walk/run turn animations.

## 2026-12-09 — Edge-safe directional framing and 180° turn animation
- Shifted normal forward movement framing farther down (target 90% viewport height) and backward-mode framing less far up (target 20%).
- Added a viewport safety clamp based on the rendered character height and screen margins so the full player sprite remains visible at either edge.
- Kept direction selection tied to the actual forward/backward mode flag; transitions remain smoothly damped.
- Enabled the dedicated 180-degree turn animation while stationary using the existing 12-frame turn sheet; movement continues to use its walk/run-specific turn sheets.
- Preserved the existing isometric camera transform, collision, movement speeds, controls, lighting and world rendering.

## 2026-12-09 — Distinct forward/reverse camera framing
- Added separate vertical screen-space targets: normal movement places the player's ground anchor at 85% viewport height; backward mode places it at 10%.
- Camera reaches movement framing faster, then follows the player at 1:1 speed using the active isometric projection.
- Corrected the recenter spring to use the vertical velocity accumulator, fixing the prior axis-selection bug.
- After movement stops, the view holds for three seconds and then returns to center with a shorter 0.16-second SmoothDamp time (fast, controlled settle).
- Kept player movement, turning, collision, animation, lighting and world rendering unchanged.

## 2026-12-09 — Camera follow and rotation correction
- Reworked follow response so the camera accelerates ahead during movement and settles into exact 1:1 tracking with the player at a screen-space foot anchor of 78% viewport height.
- On movement release, the translational camera follow now freezes immediately instead of continuing to finish its smoothing motion.
- The camera holds that framing for exactly three seconds, then smoothly returns the player to the screen center.
- Solves both screen axes through the inverse isometric projection, keeping the player horizontally centered during movement and camera rotation without sideways drift.
- Stationary turns now start camera rotation 100 ms after the character and then complete over the same turn duration; turns while walking/running remain synchronized with no added delay.
- Preserved movement, collision, controls, animation assets, lighting and world rendering.

## 2026-12-09 — Responsive isometric camera behavior
- Rebuilt camera follow around a damped screen-space anchor instead of pinning the player to a fixed offset every frame.
- On movement, the camera accelerates ahead until the player's ground point reaches 75% of screen height; after settling, camera and player move together at the same speed.
- On stopping, the camera holds its world position for three seconds, then smoothly returns the player to the exact screen center.
- During stationary turns, the player heading completes slightly before the camera rotation, adding a restrained 0.14-second camera lag.
- During turns while walking/running, camera rotation remains synchronized with player rotation; inverse isometric projection keeps the player centered on X.
- Initialize viewport dimensions before updating camera state, avoiding first-frame calculations with stale or zero-sized dimensions.
- Kept movement speed, collision, controls, sprite animation, lighting and world rendering unchanged.

## 2026-12-09 — Stable screen-space camera framing
- Removed the turn-direction camera nudge that pushed the entire scene sideways on every 45/180-degree turn.
- Replaced world-space look-ahead and spring chasing with an isometric-projection-aware screen-space anchor: the hero stays horizontally centered while the camera follows actual player position.
- During movement, smoothly places the hero 13% below the viewport center; on initial load the hero starts centered, and after five seconds idle the camera smoothly returns to center.
- Recalculates the camera world position from the live projection during camera rotation, preventing the hero from drifting sideways as the view turns.
- Leaves player movement, rotation controls, collision, animations, and world rendering unchanged.

## 2026-12-09 — Unified directional camera follow
- Replaced separate forward and backward camera-follow branches with one direction-aware world-space camera model.
- Camera lead is derived from the player's actual movement velocity, so reversing direction automatically reverses the camera lead without changing the follow rules.
- Added critically damped SmoothDamp-style tracking with bounded speed to reduce snapping, lag spikes and overshoot during starts, stops and direction changes.
- Preserved the five-second idle delay, then smoothly recenters the view on the player.
- Kept movement speed, isometric projection, controls, collision and character animations unchanged.

## 0.8.4 — Forward camera framing
- Adjusted the initial vertical framing slightly so the player starts closer to the screen center.
- In normal forward mode, anchored the player's ground point in the lower screen area using the active isometric projection, independent of heading.
- Kept backward-mode camera behavior and the five-second idle recentering behavior unchanged.

## 0.8.3 — Camera follow and rendering performance
- Reduced the per-frame ground-tile traversal to a viewport-scaled radius to avoid drawing a large off-screen grid.
- Added a world-space follow camera: it accelerates ahead of the player while moving, then tracks at the player's pace with the character held in the lower screen area.
- Applied the same follow direction when moving backward; camera recentering begins after five seconds without movement.
- Kept player movement speed, collision, controls, animation timing and world rendering engine unchanged.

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


## 2026-12-09 — Smooth forward camera follow
- Removed the per-frame hard snap of the camera to the forward follow target.
- The camera now moves toward a world-space target that places the player's ground point at the center of the lower controls area.
- The camera closes the initial gap smoothly, then naturally matches the player's movement speed.
- Kept the existing backward-movement follow and idle recenter behavior unchanged.

## 2026-12-09 — Camera turn nudge
- Added a subtle horizontal camera pan in the direction of each 45-degree turn, lasting 0.5 seconds.
- The view eases back to horizontal center on the player after the turn; the 180-degree turn uses a consistent clockwise camera nudge.
- Kept movement, camera follow, and turn animation behavior unchanged.
