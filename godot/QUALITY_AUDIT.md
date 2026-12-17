# Izorpia quality audit — current mobile rendering corrections (2026-12-14)

- Dynamic local Omni/Spot shadow maps remain disabled on the Mobile renderer, and the capsule shadow-only player proxy is removed. One low-energy directional moonlight source remains above the horizon at night and keeps its shadow map active; the actual alpha-cut Sprite3D and world geometry cast coherent night shadows through the same directional source used in daylight.
- Streetlamps use a hybrid player/camera selector. Player-near fixtures (10 m admission, 12 m release hysteresis) take priority; visible fixtures can fill unused slots while inside the 72 m camera-visible radius. The total streetlamp OmniLight count remains capped at six, leaving one Mobile slot for a traffic signal and one for an accent light. Camera-visible bulbs fade in from 12 m to a restrained 68% intensity by 24 m; previously camera-active lamps hand off into the player-local 6–12 m fade without a dark gap. One six-instance custom-data MultiMesh draws the selected bulb glows, and runtime smoke tests assert every selected glow instance remains inside its player-relative cull bounds; the former 224-instance city-wide ground-glow pool and per-bulb unique materials remain removed.
- The player sprite keeps neutral albedo and receives an isolated layer-2 character fill. The handheld flashlight activates a soft white fill on the sprite without illuminating world geometry or allocating a shadow map.
- Residential pitched roofs are thick BoxMesh slabs aligned to the outside wall eaves and overlapping at the ridge. Shed-roof shells follow the same sloped plane. Runtime tests inspect actual roof transforms and ensure merged roof meshes survive batching.
- Streaming no longer compresses each temporary chunk cache on the main thread or immediately decodes every freshly written cache. A two-cell queue cap and frame-time/FPS gate defer further generation while frame pacing is poor.
- Diagnostics capture FPS, process/physics frame time, draw calls, render objects/primitives, static memory, loaded chunks, generation queue, and per-chunk generation/cache timings. Headless CI validates logic and export; target-handset FPS still requires a fresh device log.

# Izorpia quality audit — 1.13.0

- House shells remain exterior-only four-wall geometry; there are no room interiors, floor or ceiling meshes.
- Pitched roofs use continuous, UV-mapped geometry only where used by the distant-city renderer; residential roof coverage is now validated separately using the actual thick roof slabs.
- Gable ends have explicitly wound front/rear triangles. Opaque residential wall/roof materials render from both sides to avoid dropped facades on the Mobile renderer.
- Runtime smoke checks enforce per-house shell and roof triangle budgets, roof/wall coverage and the absence of legacy shingle boxes.

# Izorpia quality audit — 1.12.0

- Streetlamp floor glow uses an explicit city-wide MultiMesh custom AABB covering all 224 instances and their 12 m footprints. The runtime audit confirms every instance lies within those visibility bounds.
- The shared ground-pool node provides the vertical offset; the effective world-space plane height is checked against the sidewalk top.
- Mobile light budget, world-space floor receiver overlap checks, residential no-LOD policy, facade/roof texture and UV assertions remain enabled.
- Headless CI verifies scene data, bounds and configuration. Final visual confirmation still requires an Android device using the Mobile renderer.

# Izorpia quality audit — 1.11.9

- Mobile local-light budgeting explicitly hides every inactive OmniLight; only the selected streetlamp/accent/signal candidates remain visible. The runtime audit verifies that inactive lights cannot occupy the light candidate list.
- Previous 1.11.8 floor receiver, streetlamp pool height, residential texture/UV preservation and post-merge LOD checks remain active.

# Izorpia quality audit — 1.11.8

- Floor-light validation checks active streetlamp influence volumes and the player's flashlight beam against rendered floor geometry after static batching. This is stronger than checking light nodes, masks, energy and material settings alone; visual confirmation on the physical Android GPU is still required.
- Streetlamp ground pools are positioned above the sidewalk top surface rather than below it.
- Mobile mesh LOD threshold is 2 px. Residential meshes are tagged before batching and their merged batches retain full geometry instead of receiving LOD simplification; roof UV and facade texture families are checked after batching.
- Existing per-pixel Lambert receiver profiles, local-light budgets, texture-library checks and full-world layout audits remain enabled.

# Izorpia quality audit — 1.11.7

- Flashlight output is fixed at its established 2.9 energy / 9 m / 26° core and 0.58 energy / 9.5 m / 42° soft fill. The ground-light problem is addressed in receiver materials and geometry grouping, not by increasing the lamp.
- Generic pixel-art texture generation is part of surface-library initialization; house facade texture and dedicated terracotta roof UV mapping are checked independently.
- Ground surfaces use per-pixel Lambert direct lighting. Asphalt, paving, grass, kerbs, road paint and crosswalk geometry are checked for render layer, material profile and survival through merging.
- Residential-frontage benches are removed. All eight benches are parented to the public-park root, placed in open seating pockets, and checked for path, plaza, flowerbed and playground clearance.
- Detail retention is improved by lowering the mobile viewport LOD threshold from 12 to 6 and raising merged-batch LOD bias to 1.25; chunk size and draw-call budget remain unchanged.
- CI verifies Godot parsing, runtime scene construction, layout/mesh/texture/lighting invariants and Android export. Visual confirmation on the physical Android GPU is still required.

# Rendering and architecture correction — 1.11.2

- Asphalt, sidewalk, curb, lane paint and crosswalks now use an explicit Lambert + Schlick-GGX light-receiver profile. The material library's generic toon/non-specular preset remains unchanged for non-ground objects.
- Surface texture/image creation and material caches moved to `WorldSurfaceLibrary`, which has no dependency on `WorldController`.
- The 360-degree city backdrop is a separate `DistantCityPanorama`: more saturated facade/roof/vegetation colours, 40 rolling hills, smooth twilight/night tinting and per-window warm emission as night increases.
- `WorldCameraRig` now owns follow, orbit, pitch, perspective and camera-height state.\n- `WorldInteractionService` owns interaction scanning, indicator display and action dispatch; it signals UI availability/messages instead of directly calling HUD methods.\n- `StaticGeometryBatcher` owns static mesh registration, material/chunk grouping, LOD generation and deferred merge scheduling.\n- `WorldDayNightCycle` now owns the in-game clock, sun/ambient transition, streetlamp and accent-light activation, emissive windows/signs, traffic-signal phases and the player's local coloured fill. It receives typed references during setup and has no world-controller callback.
- Runtime smoke tests verify material response on all five walkable hard-surface categories and verify panorama day/night parameters, lit-window shader and rolling landscape batch.
- Architecture guardrails reject direct `WorldController` references or dynamic `world.call(...)` callbacks in the six extracted components, verify the batcher is active, and cap `world.gd` at 3,100 lines. The controller is now 2,596 lines / 87 functions.
- Remaining debt: procedural city generation, camera, interactions, static geometry batching, player animation and HUD contracts still need their own staged refactors. See `ARCHITECTURE_AUDIT.md`.
- Headless parsing/smoke tests and Android export can be verified by CI. The final lighting balance, panorama composition, glow appearance, sustained FPS and thermal behaviour still require testing on the target handset.

# Rendering correction — stable blur, road response and closer skyline (1.11.1)

- Post-processing reads the screen texture through the generated linear mip chain and samples one depth-controlled LOD. There are no directional displaced taps, removing the strobing/ghost-like blur.
- Blur is softened and restricted to the far view: depth range 44–68 m, maximum mix 0.42, LOD cap 1.35. Haze is 0.055 and begins at 60 m.
- Asphalt is brighter, has roughness 0.66 and Schlick-GGX specular response. Player flashlight and nearby street lamps now retain explicit specular contribution.
- Ground-light pools use a larger 8.4 m plane only 6.5 cm above the road surface, with maximum alpha 0.36 and stronger spill. The 20 closest real OmniLights have improved range and specular intensity.
- Actual skyline ring radius is 42 m instead of 55 m, follows the player and is exposed for diagnostics.
- Headless tests validate shader structure and parameter limits, asphalt/light specular settings, pool dimensions and height, and skyline radius. The device screen still needs visual confirmation on the target phone.


- The skyline is no longer a shader-only angular silhouette. It is a real 360° 3D ring containing 144 separate low-rise building transforms, 144 roof elements, 576 window panels, 36 crowns and 36 trunks. Batches use MultiMesh, vertex colours and disabled shadow casting.
- The city plan reserves a contiguous 2 × 2 lot area for a 60 × 60 m public park; inner road, pavement, curb, marking, junction and crosswalk pieces are omitted through the park footprint.
- Park content: 28 locally generated trees, cross-shaped main walks, perimeter loop, secondary walks, fountain, planted borders, benches and a playground.
- One reserved lot contains the hospital block, accessible entrance, covered ambulance bay, ambulance model and five marked visitor parking bays. A second reserved lot contains a 10-space public parking layout with vehicles and planted islands.
- All generated houses now receive an attached garage, a segmented overhead door and a short paved driveway; facade height families are taller. Mailboxes and bins are moved toward the non-garage side.
- Wall and roof coordinates use world-space triplanar mapping; repeating plaster and staggered terracotta maps are generated at load time.
- Depth blur reconstructs view-space position and uses its radial length. Target range is 12–54 m, blur radius up to 58 px, and far haze strength 0.18. This deliberately begins defocus inside the walkable scene rather than only at its edge.
- Automated smoke checks inspect geometry and batch counts, not just shader string fragments. The Android handset still needs visual review for camera composition, material scale, overdraw, heat and sustained FPS.

# Visual, lighting and boundary correction — 1.10.5

- Panorama silhouettes are capped to a low-rise town profile: 42% small homes, 35% low two-storey residences, 18% modest blocks and 5% civic/landmark silhouettes. A distant ridge and irregular tree crowns sit behind the houses. Only rare local landmarks add a small steeple/tower above the roofline.
- Skyline windows fade on individually during dusk, with a restrained halo. Building facades and roofs darken as the world clock advances.
- Camera pitch restored from 16° to the previous 25°.
- All 224 lantern meshes use night emission. A single additive MultiMesh draws 224 radial ground pools across the whole map; 20 nearest OmniLights add real nearby illumination within the mobile light budget.
- Four invisible StaticBody3D walls border the 296 m playable ground. Each has a 10 m high BoxShape3D on collision layer 1 and no render mesh.
- House detail includes upper-storey windows on taller models and downpipe retaining straps; lamp housings have diagonal braces, collars, corner frames, an inner bulb core and finials; trees use more branch directions and layered, higher-resolution leaf clusters.
- Depth blur uses view-space depth. Its intensity and sampling radius both rise smoothly from 32 m to 73 m, before the 74 m camera far plane. The glasses defocus remains an independent overlay.
- Headless validation checks all new structures and shader expressions. A physical Android device is still required to verify the visual lighting blend, final camera composition and FPS.

# Visual and lighting correction — 1.10.4

- The distant city uses four height bands, varied building widths, roof profiles, facade palettes, balcony/floor details and rooftop structures. Warm window emission is reduced to avoid overly bright pinpoints at night.
- Chimney placement is computed from the roof plane for flat, pitched and shed-roof houses. The chimney stack penetrates the roof slightly; cap bottom meets the stack top and the opening sits on the cap.
- All 224 street-lamp glass meshes use a shared night-driven emission material and glow across the full map. Up to sixteen nearest OmniLights contribute real local illumination at once; this is an explicit mobile performance budget, not a proximity-based bulb switch.
- The idle sprite receives a small breathing-like position shift. The flashlight origin is positioned from the sprite centre plus camera-right/up vectors, keeping the source on the hand-side of the billboard while preserving world-facing beam direction.
- CI now checks chimney contact/cap continuity, 224 lamp sources and all-city emissive response, the sixteen-light local budget, idle animation state and the camera-space flashlight hand anchor.
- Godot headless tests and CI validate structure and logic; final sprite/beam alignment, skyline appearance and Android frame pacing still need on-device confirmation.

# Mobile visual correction and diagnostics — 1.10.3

- The default camera pitch is 16° instead of 25°. With the current camera size/distance and normal perspective setting, the upper part of the viewport now looks above the ground horizon, making the background sky/panorama visible during ordinary city traversal. Camera zoom/distance are unchanged.
- City angular silhouette heights were reduced to fit the visible horizon band: primarily 2–4 storey buildings, fewer medium residential blocks and rare taller buildings. The panorama remains spherical and follows camera rotation.
- Dusk/night darkening and independent per-window warm-light thresholds remain connected to the in-game clock.
- Runtime smoke tests guard against a default camera pitch that would once again hide the horizon.
- Device visual verification remains necessary to confirm the final screen-space position and balance of the skyline on the target handset.

# Mobile visual correction and diagnostics — 1.10.2

- City panorama now uses spherical sky coordinates and angular height based on EYEDIR.y. The lower-rise silhouette band was raised sufficiently to remain visible above the playable city when the orthographic camera is aimed down. It follows camera rotation around the full horizon.
- The panorama is made primarily of low-rise residential houses and 2–4 storey blocks, with a smaller share of mid-rise apartment blocks and rare taller buildings. Roof profiles vary between flat and pitched.
- The sky shader darkens the city facade/roof colors in step with the night transition. Per-window thresholds gradually illuminate warm residential windows through dusk. No world-space skyline meshes, extra shadow casters or additional draw calls are introduced.
- The time-step control advances exactly 1,800 in-game seconds (30 game minutes / 0.5 game hours). The button label, touch target and confirmation message match the new behavior.
- Runtime smoke tests check spherical panorama coordinates, angular height, gradual night windows, and the exact time change through the Android touch route.
- Visual verification of skyline placement, window glow and mobile GPU appearance remains necessary on the target handset.

# Mobile visual correction and diagnostics — 1.10.1

- City grass is rendered as 36 spatial tiles aligned with the 54 m static chunk grid instead of a single 296 m mesh. The collision plane remains continuous. One tile under the spawn area is retained for diagnostics; the other tiles enter the static merge.
- The distant skyline is generated procedurally in the sky background shader as a screen-space horizontal panorama, stable with the orthographic camera. It is independent of the 74 m camera far plane and does not add world-space draw calls or shadow casters.
- Day/night colors remain synchronized with the game clock; the skyline darkens at night.
- The flashlight begins with a downward orientation and writes explicit diagnostics on state changes. The WORLD_READY event includes a completed-scene snapshot; earlier samples during scene generation must not be treated as a final runtime state.
- Runtime smoke tests validate the tiled ground count, spatial bounds, grass lighting material/layer settings, panorama shader and unchanged camera far distance.
- Remaining device-only checks: flashlight spill on city grass at multiple positions, silhouette visibility at all camera rotations and skyline blending at day/night; FPS must be sampled after the full static merge has completed.

# Mobile visual correction and diagnostics — 1.10.0

- Android utility buttons route InputEventScreenTouch directly because the project intentionally disables mouse emulation from touch. The copy-log button is no longer mouse-only.
- Runtime diagnostics keep a capped in-memory line buffer and a flushed JSONL file. Clipboard output is read back and verified; a separate saved-log state is reported when the device clipboard API does not return the copied text.
- Camera pitch, height and perspective sliders are now inside a modal overlay, hidden by default. Their min/max ranges and setters are unchanged.
- The time-step action advances the in-game clock by exactly 30 seconds (30 / 3600 hours), refreshes the directional shadow transform and forces an immediate sky update.
- City grass now uses the same albedo brightness as the park lawn. The flashlight's narrow core remains 26 degrees; only the low-energy soft fill was slightly increased. Ground, road and merged geometry remain on receive-light render layer 1.
- Added a 500 m textured ground underlay and a two-row ring of distant buildings around the playable-city perimeter. The skyline is generated as one ArrayMesh, does not cast shadows and adds one draw call rather than one per building.
- Preserved the existing 48–73 m depth blur, glasses defocus, daytime vignette removal and shadow settings.
- CI checks background geometry and new controls. It cannot certify handset GPU performance or native clipboard behavior without a device session log.

# Mobile visual correction and diagnostics — 1.9.0

- Removed all displaced-sampling/ghost-image code. The glasses switch controls blur intensity only.
- Reconstruct view-space distance with `INV_PROJECTION_MATRIX` instead of an assumed linear depth formula. The depth blur ramp is 48–73 m, just inside the 74 m far plane.
- A low-intensity haze blend is limited to 59–74 m. Global Environment fog remains disabled.
- Daytime white vignette is removed.
- Flashlight has a 26-degree core plus a 42-degree low-energy soft penumbra; both use light mask 1 and follow the same aim. Grass/asphalt and merged geometry use render layer 1.
- A runtime logger writes JSON-lines samples every second to `user://diagnostics`, including average/max frame time, FPS, process/physics time, draw calls, rendered object/primitive counts, memory, startup phase timing, player/camera state, flashlight and ground masks/material response, sun/shadow state, LOD counts and static merge progress. Severe frame spikes are captured as separate events.
- The HUD button `КОПИРОВАТЬ ЛОГ` flushes the current file and copies the complete log to the system clipboard for sharing.
- CI validates logger creation and startup events, view-space depth shader, no ghost path, removed day vignette, and both flashlight cones.
- CI cannot verify on-device visual lighting, shadow appearance, Android frame pacing or clipboard behavior on every OEM ROM. The session log will provide device measurements rather than relying on Linux CI estimates.

# Mobile visual and startup correction — 1.8.0

- The previous 1.7.1 run confirmed 1,828 static batches and 524 generated LOD meshes. Startup now caps simplification at the nearest 96 substantial batches (512+ triangles); all other batches retain full geometry. Distant batches are merged incrementally without runtime LOD generation. No scene objects are removed.
- Far background batches are merged incrementally without synchronous LOD generation, retaining static shadow casting.
- Directional shadow transform is refreshed every rendered frame; sky, local lights and traffic signals remain on the slower update cadence.
- Flashlight, ground, asphalt and merged static geometry explicitly share render layer/light mask 1. Ground and road use diffuse Lambert response.
- Day vignette strength is 0.055 (previously 0.42). Glasses OFF has defocus scaled to 0.62 with a 0.025 subtle displaced echo. Always-on depth blur spans 30–68 m, followed by a localized 50–72 m atmospheric-perspective blend; Environment fog remains disabled.
- CI verifies the new shader controls, shadow transform, surface/light masks, full scene construction and Android export.
- CI cannot measure handset FPS or certify the appearance of shadows, flashlight coverage or blur; those still require on-device playtesting.

# Mobile visual and startup correction — 1.7.1

- Light3D uses `light_cull_mask`, not `cull_mask`. The player fill light and sun now use the correct property. Character Sprite3D remains on render layer 2; sun culls layers 1+2, while the player-only colored fill culls layer 2.
- Initial merge radius reduced to 78 m (camera far plane 74 m); remaining groups merge at two groups per rendered frame to reduce background CPU spikes.
- Initial full-world run reached playable state in 14.76 s. The prior all-at-once flow required ~31 s. This does not yet include the remaining distant merge time.
- Shadow-casting batches, protected lamp/signal poles, tighter 26° flashlight, strong depth-aware boundary/glasses blur and phase timing remain as documented in 1.7.0.
- CI must confirm all runtime checks and APK export. Actual visuals and FPS must still be verified on the handset.

# Mobile visual and startup correction — 1.7.0

- Root cause of missing shadows: `_combine_static_geometry()` set every merged `MeshInstance3D.cast_shadow` to OFF. All merged static batches now cast the directional shadow; near-field shadow distance is 28 m with 0.45 blur and 0.90 opacity.
- Root cause of missing poles: slender lamp/traffic support meshes were fed to aggressive LOD simplification. They are now marked `preserve_runtime` and excluded from merged LOD batches.
- Flashlight cone tightened to 26° (was 54°), 9 m range, 2.9 energy.
- Boundary blur has a stronger 42–70 m depth ramp, 26 px max edge radius, and a separate environmental glasses defocus from 7 m onward (36 px additional radius). The player remains sharp at close depth.
- Sprite3D is shaded and isolated on render layer 2. A dedicated cull-mask-2 OmniLight follows the color and attenuation of the nearest active world lamp/sign/signal, while the directional sun illuminates layers 1 and 2.
- Runtime geometry merge now prioritizes chunks intersecting the 88 m spawn view and releases gameplay control immediately after the near field is ready; remaining chunks merge in the background, nearest-first. This reduces perceived load time without dropping distant geometry. Phase and total merge timings are printed.
- Runtime LOD generation no longer calls `get_faces()` for each merged chunk; triangle counts are computed from surface arrays and small meshes below 256 triangles skip simplification.
- CI validates cast-shadow batch counts, protected vertical supports, colored player fill, blur toggle, final merge completion and APK export. Actual shadow appearance and FPS must still be inspected on the phone.

# Mobile performance and streaming correction — 1.6.2

- 36 m merged chunks still produced 2,910 material/chunk batches. The current 54 m grid is expected to reduce this to approximately 1,300; CI enforces a maximum of 1,800.
- Manual visibility-range fade is disabled because a chunk-origin cutoff on 54 m cells can hide near-edge geometry too early. The camera frustum handles culling; the fullscreen spatial depth shader blurs the final 48–69 m of view before the 74 m far plane.
- Viewport LOD threshold is 12 and merged-batch LOD bias is 0.25 to favor earlier distant simplification.
- CI still needs to confirm the depth shader compiles and full-world tests pass. Device FPS remains unverified until measured on the handset.

# Mobile performance and streaming correction — 1.6.1

- The 24 m merged layout still produced 3,859 material/chunk batches. The merged cells are now 36 m; CI enforces a maximum of 2,000; measured count is 1,899.
- CanvasItem does not support `hint_depth_texture` in Godot 4.4.1. Boundary blur now uses a fullscreen spatial quad attached to the camera, where screen and depth textures are supported on the Mobile renderer.
- The depth blur band remains 48–69 m and chunk fade begins over the final 8 m before the 74 m view cutoff. LOD is generated from merged geometry with a stronger early-reduction bias.
- Previous full-world counts: 33 mailboxes, 23 bins, 18 benches, 15 hydrants, 12 newspaper boxes and 9 bike racks. Sidewalk-clearance tests remain enabled.
- Device FPS is not certified by CI; measure on the target phone after installation.

# Mobile performance and streaming correction — 1.6.0

- The previous mesh/material/chunk MultiMesh key generated 7,258 groups. The new path merges static triangles by material + 24 m cell into one ArrayMesh per group to reduce draw submissions.
- Geometric LOD is generated on merged batch meshes, covering the bulk of static geometry rather than only 44 complex source meshes.
- The far edge uses an 8 m visibility fade plus a stronger depth-driven blur band from 48 to 69 m. Atmospheric fog remains disabled.
- 3D render scale is 0.68. Active local lights are capped to four street lamps, three facade/sign lights and two traffic signals; lighting updates run less often.
- Frontage props are placed in the strip beyond the 5.125 m sidewalk/kerb corridor with a 20 cm safety margin. Runtime tests reject any prop inside the corridor.
- Flashlight uses a 54-degree cone, 9.5 m range, lower aim, higher diffuse energy and zero specular output.
- CI validates world startup, merged-batch count, generated LOD levels, prop/interactable counts, sidewalk clearance, blur settings and Android export. CI does not measure phone FPS.

# Latest revision — mobile streaming and street interaction pass

- **Why FPS was low:** 12 m chunks fragmented the same city geometry into thousands of separate MultiMesh batches. The new 36 m block-sized chunks reduce batch/draw-submission overhead; the runtime smoke test enforces a maximum of 1,800 batches.
- **Detail progression:** viewport LOD threshold is 8 px, batch bias 0.45, and generated LOD now includes meshes with 16+ source triangles. Detail is selected by projected size and returns as the player approaches. The camera far plane is 74 m.
- **Streaming edge:** a depth-texture blur ramp runs from 28 m to 64 m before chunk culling; this is not atmosphere fog and does not darken the whole scene. It remains active with glasses ON.
- **Mobile rendering:** 3D internal scale is 0.8 while HUD controls remain full resolution. Traffic-light geometry is retained at the central nine junctions; streetlamp details are simplified; local-light updates are throttled to about 6 Hz and capped at 8 lamps, 6 facade/sign lights and 4 traffic signals.
- **Street furniture:** park objects remain, and additional benches, bins and mailboxes are placed on residential frontage land only after checks against the clear sidewalk corridor and neighboring house footprints.
- **Interactions:** inspect targets now include bins, mailboxes, planters, selected lamps and windows in addition to fountain, market, benches, noticeboard and church.
- **Flashlight:** grass and park grass now use Lambert diffuse with lower normal strength; flashlight cone is wider, brighter and aimed lower.
- **Verification:** CI asserts world LOD generation, batch count, interactive prop groups, culling distance and glasses/uniform behavior. CI cannot produce a trustworthy FPS result for the target Android GPU.


## 1.4.1 verification correction

- Godot 4.4.1 does not expose `Environment.fog_depth_enabled`. Assigning it aborted `_make_environment()`, leaving `sun` null and preventing day/night lighting from updating.
- The actual pre-fog baseline is commit `507134d`; commit `831d339` already had distance fog enabled.
- A screen-texture post pass controls depth blur; native camera DOF is not relied on for Android.

# Full level lighting and placement audit — 1.11.4

## Findings corrected
- Texture-backed materials previously inherited TOON diffuse and disabled specular from the generic stylized material cache unless a particular builder explicitly overrode them. This caused inconsistent light response across road, sidewalk, park paths, parking, hospital access, residential driveways and roof tiles.
- The atlas loader sliced four texture families and then unconditionally replaced them with procedural images. It now retains valid atlas tiles and generates only missing texture families.
- Street-furniture checks used only each prop's pivot and treated the deliberately removed park roads as active roads. They now account for rotated footprints and the actual road-segment list.
- Park noticeboard, flowerbeds, playground and benches were moved clear of the promenades, perimeter walk and central plaza.
- Nearby lamp radius was shorter than the nominal 36 m spacing between post positions. It now reaches the midpoint without increasing the 20-light mobile budget.

## Automated coverage
- Count every texture-backed receiver mesh at generation time and reject missing Lambert / specular profiles.
- Validate merged receiver batches still use render layer 1 and the standardized material profile.
- Validate furniture footprints against road, curb, sidewalk, park promenades/plaza, playable bounds and nearby house footprints.
- Check exactly 45 tree branch/foliage components per procedural tree (3× the previous 15-component budget).
- Check mergeable source meshes are removed after static batching; only explicitly protected runtime meshes may remain.

## Limitations
Headless CI validates generated coordinates, material settings, layer masks, cleanup logic and APK export. It cannot reproduce the Android GPU, guarantee visual light falloff, or measure frame pacing, thermals or long-session FPS. Device-side visual inspection and log-based performance measurements remain required.

## CI
The Android workflow runs the full Godot import/parse pass, LOD smoke test, full-world runtime scene audit and arm64 debug APK export on pushes to the 1.11.4 audit branch.


# House facade integrity correction — 2026-12-13

- The prior shell generator cut window and door openings out of the exterior wall mesh. With the stylized exterior detail meshes and oblique mobile camera, these cuts exposed missing wall regions rather than providing a useful hidden-surface optimization.
- Restored four continuous exterior wall planes (8 triangles per shell), retained outward-facing normals and back-face culling, and kept windows/doors as separate exterior details. No interior shell surfaces were introduced.
- The pitched roof remains two continuous UV-mapped panels; no per-shingle box geometry was reintroduced.
- Runtime smoke now enforces exactly eight shell triangles per house and the existing roof triangle budget. Android visual inspection remains necessary to confirm facade coverage at all camera angles.


# Layered rain rendering — 2026-12-13

- Replaced uniform 2D line drawing with a screen-space shader containing three distinct rainfall depth layers, per-cell variation, wind drift and restrained screen refraction/highlights.
- Preserved the world-space MultiMesh precipitation field and all existing puddle/wetness/ripple behavior.
- Headless CI validates shader resource assignment and required shader layers. It cannot assess visual realism, mobile GPU cost or screen-space appearance on the target device.


# Opaque residential shells and smooth rain — 2026-12-13

- Exterior house walls use two-sided opaque material culling so incorrect face winding or mobile view-angle differences cannot expose a missing facade. Window panes are explicitly opaque and no room/interior meshes are authored.
- Rain shader now uses derivative-based antialiasing and softer streak widths across three depth layers. Screen distortion/highlight strength is reduced so rain remains visible without the pixel-grid look.
- Headless CI validates material policy and shader source structure; final facade visibility and rain appearance still need handset inspection.


## 2026-12-13 — camera-directed lighting and rain refinement

- Active street OmniLights are selected from the current camera viewport with a forward-facing score and player-distance bias, within the existing Mobile light budget.
- Residential facades retain two-sided opaque culling; windows are opaque, and no interior room surfaces are authored.
- The anti-aliased layered rain shader is retained; world-space streak width and contrast are reduced.
- The static geometry batcher still merges the city into persistent batches. True off-screen chunk unload/reload is not implemented in this change.


# Camera-frustum chunk streaming and light lifecycle — 2026-12-13

- Added WorldChunkBuilder and WorldChunkStreamer as separate modules. Static batches and top-level gameplay roots are grouped into 72 m cells, serialized as compressed PackedScenes, and reloaded once as a validation before the original live world can be released.
- Chunk activation uses the expanded cell AABB against the current camera frustum and view-distance limit, with a 24 m player safety radius and 14 m unload hysteresis. Streaming updates run every 0.2 s and load at most two chunks per update to cap frame-time spikes.
- The world-to-chunk hand-off is two-phase: source chunks stay visible while all chunk files are saved/verified; only after successful verification are original nodes queued for deletion and currently visible chunks instantiated.
- Code-created node groups are persisted in packed scenes. Interactable target Node references are converted to relative NodePaths and restored after the chunk hierarchy is instantiated. Collision shapes, house geometry/detail groups, street props and traffic signal assemblies remain part of their owning chunk.
- Day/night registries are cleared before the original roots are released, then rebuilt from currently loaded chunk roots. This includes streetlamp point lights, accent lights, opaque window/sign/lamp glow materials and traffic-signal phase state. On unload these references are unregistered before nodes are freed.
- Newly loaded asphalt/paving batches receive the current wetness roughness/specular response. The shared weather/material library remains active; rain, puddles and ripples are not recreated per chunk.
- Existing camera-screen scoring for lamps is retained. Accent and traffic-signal point lights use the same camera-visible scoring and are limited by the existing Mobile light budgets.
- Source geometry/LOD caches are cleared after successful chunk serialization to release unused memory. Shared imported textures, surface-library resources, terrain and distant panorama remain global low-cost scene resources.
- Headless CI forces a complete initial loaded world for the legacy full-map gameplay assertions, then runs a separate culling/reload probe. Device-side GPU memory, FPS, lighting appearance during rapid turns and initial startup peak memory still require handset profiling.

## Important limitation
The procedural city is still generated and statically batched in full once at startup before it is partitioned and serialized. This implementation unloads off-screen chunks after that one-time build and restores them on demand; it does not yet remove the initial full-world generation memory peak. Eliminating that peak requires converting each city/prop generator to build deterministic chunk scenes directly from spatial seeds, a separate larger refactor.

 
# Streamed-world regression corrections — 2026-12-13

- Traffic signal phase offsets are assigned after the lane/orientation branch computes them. Runtime smoke verifies 18 roots at phase 0 and 18 roots at phase 9.
- Interactable marker metadata stores relative NodePaths for both action targets and sibling highlight indicators. Reload restores both references before the chunk enters the live scene.
- Streamed surface material updates run for all wetness values, including zero, restoring cached base roughness/specular on drying.
- The traffic-signal simulation clock advances even when no signal chunk is registered; reloaded signals join the current phase instead of a stale one.
- Chunk visibility uses conservative AABB/frustum plane intersection. Camera frustum planes face outwards, so a chunk is rejected only when its nearest AABB vertex is outside at least one plane.
- Runtime smoke tests exercise partial AABB intersection, full outside rejection, phase metadata distribution, indicator links after reload, dry streamed surface restoration and clock progression without registered signal roots.

- Flashlight regression assertions and diagnostics resolve asphalt through the preserved `surface_road` group. This verifies the actual merged/chunked mesh and its world-light layer, rather than relying on a source segment name removed during batching.


# Runtime resident-memory cap — 2026-12-15

- Android enters through `build_dynamic_world`: it registers metadata for 36 spatial cells and creates cell geometry on demand. The complete generated city is not constructed before streaming starts.
- Production streaming now has a hard budget of 16 resident-or-reserved chunk slots. The reservation includes loaded roots, queued generations, the currently generating cell and roots waiting for end-of-frame deletion.
- Eligible cells are ranked by horizontal distance to the player. The player safety zone and camera-frustum cells share the same fixed budget; cells outside the selected set are unloaded. Existing unload hysteresis is retained.
- A cache-write failure no longer makes a chunk permanently resident. The root is released after it leaves the selected set and is regenerated from its deterministic spatial seed when requested again. Unreadable cache files are discarded before regeneration.
- Headless CI retains its explicit full-city override for legacy whole-world assertions. Android does not enable it. A dedicated smoke probe disables the override, makes all cells eligible and verifies the 16-cell limit, then restores the headless test state.
- Diagnostics record loaded, reserved, pending-unload, peak-reserved and uncached resident chunk counts alongside frame-time and memory samples.
- This limit applies to generated chunk scenes, not to every byte of process RAM. Shared textures, shaders, terrain and the lightweight distant-city panorama remain global resources. Device profiling is still required to quantify handset RAM and frame pacing.

## 2026-12-13 — World-generation extraction

- Extracted deterministic spatial plans for city blocks, contiguous house indices, tree positions, streetlamp placements, road segments and coordinate-based seeds.
- Moved mesh registration, primitive reuse and receiver-material metrics into a typed generation context.
- Extracted terrain, city-block orchestration, residential building/facade construction, vegetation, street furniture/layout audit, streetlamps and traffic signals into dedicated modules.
- Preserved the original generation order, house indices, object names, node groups, material parameters, collision shapes, interaction messages and loading-progress stages.
- Kept the existing scene/HUD compatibility surface. No public API, dependency, renderer, package identity or technology change is intended.
- Added deterministic-plan smoke tests to CI. Full runtime scene smoke and Android export remain mandatory.
- Initial whole-map generation is unchanged; on-demand chunk generation remains the separately scoped PR17.



## Integrated streaming and lighting validation
- Full-stack Android validation run #441 passed Godot parsing, mesh LOD, full-world runtime smoke, deterministic generation and Android export.
- Follow-up regression coverage includes attached-garage collision deferral and camera-to-player streetlamp hysteresis at 11.8 m.
- A fresh run is required after any change to the integration branch; see PR #52 for the current artifact and result.
