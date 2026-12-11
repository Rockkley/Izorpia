## 0.6.0-prototype — Zebra crossings, animated traffic lights and clear pedestrian routes

- Added zebra crossings to every approach of the nine town intersections, with six high-contrast stripes per crossing.
- Added four detailed three-aspect traffic-signal assemblies per intersection. Red, amber and green lenses animate in alternating phases for perpendicular traffic flows; the active lens emits a coloured local light near the player.
- Increased streetlamp brightness from 0.48 to 1.65 energy, range from 8.8 to 12.8 units and the active nearby lamp budget to sixteen. Bulb emission is stronger at night.
- Restored real local lights outside illuminated windows and increased their strength/range. Window and shop-sign sources now illuminate a larger section of the street; fourteen nearby façade/sign sources can contribute at once.
- Repositioned street lamps, benches, bins, planters and wayfinding signs toward the building-side edges of sidewalks to preserve a continuous walking route.
- Added a subtle breathing sway to the enabled flashlight while the player is stationary.
- Changed flashlight reverse-mode transitions to advance by a positive 180-degree turn both entering and leaving the “back” mode; the angle is wrapped after animation.
- Increased Android prototype version to 0.6.0 (version code 17).
- Validation: GDScript parsing, headless scene startup and ARM64 APK export must pass. Actual light spread, signal visibility, walkway clearance and mobile FPS still require device review.

## 0.5.0-prototype — Detailed stylized low-poly environment models

- Rebuilt house facades with stone plinths, corner quoins, string courses, cornices, paneled doors, deep framed windows, shutters, louvres, mullions, flower boxes, wall sconces, downpipes and shopfront awnings.
- Corrected the gable roof silhouette and added individually modelled roof shingles and ridge caps.
- Added projecting balconies with stone slabs, brackets, metal rails and balusters on selected houses.
- Replaced simple spherical trees with faceted multi-cluster canopies, branching trunks, multiple foliage tones and occasional fruit. Park and roadside trees share the same model builder.
- Rebuilt streetlights as cast-iron lantern assemblies with plinths, tapered poles, decorative collars, braces, glazed housings, canopies and finials. Arms are oriented toward the road.
- Replaced flat benches with timber slats and cast-metal frames; rebuilt waste bins as ribbed cylindrical street props; added stems, leaves and flower heads to planters.
- Kept static environmental geometry batched by material and spatial chunk for mobile performance.
- Increased Android prototype version to 0.5.0 (version code 16).
- Validation: GDScript parsing, scene startup and ARM64 APK export must pass. Visual style, collisions and FPS require in-game review.

## 0.4.1-prototype — Finalized non-overlapping road intersections

- Rebuilt each junction from road strips plus one dedicated intersection square. The perpendicular road surfaces now meet edge-to-edge instead of overlapping in the depth buffer.
- Split straight sidewalk and curb segments around crossings and added four corner sidewalk pads and curb caps at each junction.
- Kept dashed lane markings on road segments only, with junction squares clear of duplicated markings.
- Increased Android prototype version to 0.4.1 (version code 15).
- Validation: Godot parsing, scene startup and Android ARM64 export must pass. Visual seams and curb transitions still require on-device inspection.

## 0.4.0-prototype — Perspective camera, illuminated façades, clean junctions and surface relief

- Added independent camera controls for pitch, vertical height and perspective strength. The perspective slider transitions from the original orthographic isometric view to a perspective lens while compensating camera distance to keep player framing nearly constant.
- Added real point lights outside illuminated house windows and shop signs. Only the six closest façade/sign lights are enabled at once to bound mobile lighting cost.
- Rebuilt road geometry as non-overlapping road, curb and sidewalk segments around junctions. Dashed road markings stop before crossings.
- Replaced the manual 33-post layout with 48 street lamps at sidewalk mid-block positions. No lamp is placed on a carriageway or at the center of an intersection; only the closest 12 contribute local light.
- Generated tangent-space normal maps from the painted surface atlas, enabled mipmaps and nearest-with-mipmap filtering, and retained world-space triplanar mapping. Painted textures now respond to light with restrained fake relief; this does not add mesh geometry.
- Increased Android prototype version to 0.4.0 (version code 14).
- CI validation must pass GDScript parsing, headless scene startup and ARM64 APK export. Camera feel, local lighting, relief strength and FPS still require target-device verification.

## 0.3.1-prototype — Restored flashlight input, non-stretched textures and player shadow

- Reworked the “СВЕТ” control to process Android screen-touch coordinates directly; the control now stays synchronized with flashlight state even when mouse-from-touch emulation is disabled.
- Changed textured environment materials to world-space triplanar mapping with a fixed world-scale tile density, so texture tiles repeat over large surfaces rather than stretching across the whole mesh.
- Replaced the nearly flat player shadow caster with a full-height shadow-only capsule positioned above the pavement surface. Reduced directional-light normal bias to preserve nearby ground shadows.
- Softened street-lamp illumination to 0.55 energy with 9-unit range and stronger distance falloff; up to 12 nearby lamps can illuminate the surrounding environment.
- Increased Android prototype version to 0.3.1 (version code 13).
- CI validation must pass GDScript parsing, headless scene startup and Android ARM64 export. On-device touch behavior, shadow placement, material appearance and performance still require verification.

## 0.3.0-prototype — Stronger vignette, denser lamps and corrected player shadow

- Increased daytime vignette contrast and widened the edge falloff so it remains visible on mobile displays; nighttime edges become broader and darker.
- Replaced the tall player shadow caster with a flattened ground-level 3D caster. It follows the directional sun and is removed from rendering when daylight fades, preventing a grey contact mark at night.
- Increased street-lamp coverage from 21 to 33 posts by filling long gaps along the main avenue. Bulbs remain emissive; only the eight nearest point lights illuminate geometry to bound mobile cost.
- Kept the existing six-color window and sign emission palette, driven by the day/night cycle.
- Confirmed camera pitch defaults to 25° and the HUD slider reaches 0°.
- Confirmed the reverse-facing exit animation uses the mirrored turn frames so its visual rotation direction matches entry.
- Increased Android prototype version to 0.3.0 (version code 12).
- Validation: CI parsing, headless scene startup and ARM64 APK export required; target-device appearance and shadow behavior still need verification.

## 0.2.9-prototype — Night lighting, daylight-correct shadows and illustrated surfaces

- Made the screen vignette visibly present during daytime and substantially stronger at night, using a ColorRect UV gradient with a wider falloff.
- Replaced the unshaded grey contact ellipse with a shadow-only 3D player proxy. Its cast shadow follows the directional sun and disappears naturally when the sun goes below the horizon.
- Increased the street-lamp network from 12 to 21 posts. All bulbs glow at night while only the eight nearest point lights are active for mobile performance.
- Added six color variations for illuminated windows and shop signs, with emission intensity driven by the day/night cycle.
- Added a painted four-material atlas for plaster, asphalt, grass and terracotta. Applied it to roads, sidewalks, walls, roofs and park ground using nearest-neighbor filtering.
- Set the default camera pitch to 25° and expanded the slider range down to 0°.
- Mirrored the reverse-facing exit turn animation so entering and leaving that mode retain the same clockwise visual rotation direction.
- Increased Android prototype version to 0.2.9 (version code 11).
- Validation: CI parsing, scene start and Android export are required; appearance, lighting budget and shadows still need device-level review.

## 0.2.8-prototype — Android white-screen fix

- Fixed the Android white-screen regression introduced by the 0.2.7 fullscreen post-processing pass. The vignette no longer samples the screen color/depth or writes an opaque fullscreen result; it blends a transparent tint over the rendered scene.
- Replaced the custom depth-sampling blur with Godot 4.4.1's native CameraAttributesPractical depth-of-field, supported by the Mobile renderer. The focus follows the player; blur remains restrained with “ОЧКИ” enabled and increases when disabled.
- Kept the daytime white vignette and expanding/darkening nighttime vignette.
- Increased Android prototype version to 0.2.8 (version code 10).
- Validation: GDScript parsing, headless scene start and Android APK export must pass. Actual Android display and blur strength still require device verification.

## 0.2.7-prototype — Smooth turn lighting, grounded shadow and depth-aware vision

- The flashlight now eases through the reverse-facing 180° turn instead of snapping when the “Назад” control is tapped. Its beam direction follows the same smooth facing transition as the player; walk/run sway remains layered on top.
- Restored and strengthened the soft contact shadow beneath the player, anchored to the sprite's foot origin with a small visibility offset so it is not buried in the road surface.
- Reworked the camera-pitch slider touch handling: Android screen touches and drags are mapped directly to slider values while retaining independent multitouch controls. Moved the control down from the screen edge and enlarged its panel.
- Added a persistent screen vignette: subtle white at daytime, gradually darker and wider as night falls.
- Added depth-aware blur relative to the player's camera-space depth. It remains subtle with the default-enabled “ОЧКИ” toggle; turning glasses off increases blur strongly with distance.
- Increased Android prototype version to 0.2.7 (version code 9).
- Validation: CI must parse all GDScript, start the main scene headlessly and export the ARM64 Android APK. Post-processing appearance, touchscreen slider behavior, contact-shadow alignment and performance still require on-device review.

## 0.2.6-prototype — Night-darkened player, mounted flashlight and clearer pixel-art surfaces

- Added a daylight-driven cool night tint to the shaded player sprite. The sprite continues to receive 3D lighting and building shadows, but no longer stays bright against the dark night environment.
- Moved the flashlight emitter back to the torso center (0.025 units forward, 0.92 units high), reduced energy from 1.7 to 1.25 and range from 10.5 to 8.5, and slightly widened its cone.
- Increased gait-linked flashlight sway so both walking and running produce visible yaw, pitch, lateral and vertical motion. Running has a faster cycle and larger amplitude; sway fades smoothly when the character stops.
- Kept the camera elevation slider and live degree readout (25°–60°).
- Reworked the procedural surface tile into larger, higher-contrast 2×2 pixel clusters, switched to strict nearest filtering and reduced UV repetition. This makes the dither texture read as intentional pixel-art shading rather than fine noise, while retaining toon lighting.
- Increased Android prototype version to 0.2.6 (version code 8).
- Validation: Godot editor parse, headless scene-start smoke test and ARM64 Android export are required in CI. Actual night visibility, beam attachment/sway, texture scale and mobile frame pacing still need on-device review.

## 0.2.5-prototype — Lit player, moving flashlight, adjustable camera and pixel-textured world

- Enabled environment lighting on the player Sprite3D so its original pixel-art texture now receives world light and can become dark at night. Kept alpha-discard and nearest filtering unchanged.
- Moved the flashlight emitter closer to the torso (from 0.28 to 0.10 units forward and from 1.35 to 1.08 units high), reduced light energy from 3.0 to 1.7, shortened the cone range from 13 to 10.5 and narrowed its angle slightly.
- Added restrained flashlight yaw/pitch sway and small emitter movement tied to actual walk/run motion. Running produces a faster and more pronounced sway; the light smoothly settles when the player stops.
- Added a top-center camera elevation slider, adjustable from 25° to 60° with the current value displayed. The initial 36° setting preserves the existing camera angle.
- Generated a small seamless Bayer-dither pixel tile and applied it to all procedural 3D materials with nearest-neighbor filtering, mipmaps and toon diffuse shading. This adds consistent pixel-art surface texture without replacing the original player sprite sheets or adding large texture assets.
- Increased Android prototype version to 0.2.5 (version code 7).
- Validation: Godot editor parse, headless scene-start smoke test and ARM64 Android export are required in CI. Sprite lighting, flashlight sway, slider usability and final visual texture density still need on-device review.

## 0.2.4-prototype — Proper night cycle, grounded contact shadow and illustrated 3D shading

- Reworked the day/night cycle so the sky palette, sky energy, ambient fill, exposure, saturation and sun intensity all fade together. Street lamps and their emissive bulbs now switch on as daylight falls. Ambient color fades smoothly every frame, while the low-resolution sky radiance map updates incrementally once per second to avoid needless per-frame sky recaptures. The full 24-hour cycle takes five real-time minutes; starting at 09:00, sunset begins after roughly 1 minute 53 seconds.
- Reduced the directional shadow range from 48 to 26 world units, enabled the low mobile soft-shadow filter, and softened the sun's angular shadow edge. This concentrates the available mobile shadow-map detail around the playable camera.
- Disabled the misleading long shadow cast by the upright billboard sprite and added a soft elliptical contact shadow directly under the character's feet.
- Restricted per-frame torso-centroid correction to the default forward-facing ("away") walk/run atlases. Reverse-facing ("toward") atlases now use one constant center for every frame, preventing the new correction from shifting the character sideways during the reverse run.
- Applied built-in toon diffuse shading, disabled glossy specular highlights and added a restrained rim-light accent to world materials. The original sprite sheets retain nearest-neighbor filtering and unshaded colors.
- Increased Android prototype version to 0.2.4 (version code 6).
- Validation: Godot editor parse, headless scene-start smoke test and ARM64 Android export are required in CI. Device-level shadow softness, frame pacing and animation playback still require an on-device check.

## 0.2.3-prototype — Closer camera, stable forward gait and complete street dressing

- Tightened the orthographic camera from 9.5 to 8.2 and shortened its orbit offset proportionally, preserving the existing isometric angle and follow behavior.
- Widened the sidewalks from narrow 0.42-unit strips to 1.55-unit pedestrian walkways and made the curbs more substantial.
- Added four street benches, four raised flower planters, four public waste bins and four direction signs around the central streets. Added shopfront signboards to selected house facades.
- Added static collision volumes to the new street furniture so the player cannot walk through benches, planters, bins or signposts.
- Improved sprite alignment beyond a shared atlas crop: each walk/run pose now calculates a torso-band alpha centroid and offsets the sprite to keep the body center stable while arms and legs swing. This specifically targets residual horizontal jitter in the forward/back movement atlases.
- Increased Android prototype version to 0.2.3 (version code 5).
- Validation: Godot editor parse, headless scene-start smoke test and ARM64 Android export are required in CI. Device-level visual/FPS validation remains separate.

## 0.2.2-prototype — Camera, scale, animation stability and controls

- Brought the orthographic camera closer (size 12.0 → 9.5) and shortened its orbit offset proportionally.
- Increased residential building footprints and wall heights, enlarged doors/windows, raised and widened trees, and made street lamps taller/thicker so the scene reads at a more believable scale beside the 1.85-unit player sprite.
- Fixed sprite-frame jitter: all frames from each atlas now use one shared alpha-bounds rectangle and stable center/foot anchor. Previously each pose was cropped independently, changing Sprite3D dimensions and center as limbs moved.
- Rotated the 3D flashlight and its emitter offset from the player's interpolated world-facing heading, including reverse-facing mode.
- Rebuilt HUD placement around viewport width/height constraints. The left pair and right triple are edge-anchored, buttons scale down on narrow screens, and the 180°/flashlight controls remain inside the viewport with separate touch hit areas.
- Bumped Android prototype version to 0.2.2 (version code 4).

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
