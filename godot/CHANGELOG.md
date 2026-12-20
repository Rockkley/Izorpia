## 2026-12-14 — Restore player-near lighting, solid roofs and frame pacing

- Removed the night-only local Omni shadow-map budget, flashlight shadow maps and the capsule shadow-only proxy. A single low-energy directional moonlight source remains above the horizon at night and casts world/player shadows; the actual alpha-cut Sprite3D casts its real silhouette in both daylight and moonlight. Local lights and the flashlight no longer allocate shadow maps.
- Streetlights are selected by horizontal distance to the player, not camera visibility: activate within 10 m, fade out to 12 m, and cap the active set at six. The static bulb geometry uses one shared non-emissive material; a single custom-data MultiMesh renders only the active nearby bulb glows. The former 224-instance city-wide ground-glow pool and per-bulb unique materials are deleted, avoiding a draw call per lamp.
- Moved residential roofs to thick BoxMesh slabs. Pitched slabs span the full wall edges and overlap at the ridge; shed shells and the rotated slab share the same calculated roof plane. Runtime checks inspect actual pre-batch roof nodes and post-batch roof meshes.
- Removed the per-chunk save-then-immediate-decode verification from gameplay streaming. Cache loading is timed when a cached chunk is genuinely requested. Cache writes no longer use compression on the main thread.
- Incremental streaming now waits for a healthier frame before starting another 72 m cell. The diagnostics snapshot records FPS, process/physics frame time, draw calls, render objects/primitives, static memory, loaded cells, generation queue and generation/save/load timings, local light radius, active lamp count, character fill state, sprite shadow state and sun shadow state.
- CI validates the GDScript, captured pre-batch roof dimensions/transforms, directional day/night shadows, no local shadow maps, player-radius lamp gating, chunk-cache reload and Android debug export. Roof audit measurements are stored on each house before static batching consumes the temporary mesh nodes. Real device frame pacing and visual quality still need a fresh handset log.

## 2026-12-14 — Complete exterior house shells and roof closure

- Closed the visible wall-to-roof gaps across all five generated residential roof styles. Flat roof decks overlap the wall line, pitched roof eaves are aligned to the actual wall boundary, and shed-roof houses use a sloped-top four-wall shell that fills the high-side facade wedge.
- Residential exterior walls remain opaque and exterior-only, but now render two-sided to avoid missing facades from mobile back-face/winding differences. No interior wall, floor, or ceiling geometry is added; each base shell stays at eight triangles.
- Runtime mesh tests verify outward face winding and the shed-shell roof profile. Full-world smoke tests verify all five roof styles, wall/roof overlap, zero interior meshes, and the two-sided material specifically on merged base-wall batches (not on unrelated window/trim meshes).
- CI exports an Android debug APK. Final visual coverage and performance still require checking on the target handset.

## 2026-12-14 — Nighttime shadows from local light sources

- Streetlamps, facade/sign accent lights and traffic-signal OmniLights now use the lower-cost dual-paraboloid shadow mode.
- At night, the two nearest active local OmniLights in the current camera view cast real-time shadows. The separate illumination budget remains unchanged; inactive or unselected lights do not allocate shadow maps.
- The player flashlight now casts a SpotLight shadow while enabled. Its soft-fill cone remains shadowless.
- The character's shadow-only capsule is submitted at night whenever daylight, a nearby world light or the flashlight can illuminate the character. It is hidden again when no source can produce a meaningful shadow.
- Runtime smoke coverage checks source shadow modes, the local shadow budget, flashlight shadow toggling, nighttime character shadow submission and daytime shadow shutdown.
- Godot/Android CI validates scene logic and exports an APK. Actual shadow quality, mobile GPU cost and frame pacing still require inspection on the target handset.

## 2026-12-14 — Player-radius streaming and bounded startup generation

- The first Android world build now queues one nearest chunk instead of every chunk inside the initial camera frustum. Further visible cells are generated incrementally, one per streaming step, to avoid concentrating world-generation work into the first playable frames.
- Chunk admission distance is measured against the owned 72 m cell, not the expanded 18 m culling margin. New cells must be within the configured camera visibility distance and camera frustum (with a small close-player safety radius); already loaded cells use a 14 m radial unload hysteresis.
- Chunks that become irrelevant while generation is in progress are discarded and their runtime references unregistered instead of being kept resident.
- Unloaded chunk roots are hidden, removed from the day/night registries and queued for destruction. Cache files remain on disk for reload; the scene tree and its live Node resources are reclaimed.
- Runtime smoke coverage now checks the exact visibility boundary, hysteresis, the one-cell startup/tick budgets, and that off-screen chunk roots are actually destroyed before restoration.

## 2026-12-14 — Preserve live interaction links during chunk caching

- Restore Node references from their serialized relative paths on the still-live generated chunk immediately after cache packing. Previously the packing preparation removed indicator/target metadata from the live tree as a side effect, so interactables in chunks that stayed resident lost their sibling highlight reference.

## 2026-12-14 — Streamed lamp material registration

- Keep the world-level lamp emissive-material reference synchronized when each spatial chunk generates its streetlamps. The day/night controller already registers each chunk's material; this restores the scene-level reference used by runtime diagnostics and lighting controls.

## 2026-12-14 — Chunk boundary ownership

- Made regional lamp and traffic-signal selection half-open on each axis, matching city-block and vegetation ownership. This prevents duplicate fixtures when a position lies exactly on a shared chunk edge.

## 2026-12-14 — Building shell culling and roof visibility

- Structural house walls now use back-face culling; the shell remains four exterior wall planes only, with no interior wall, floor or ceiling meshes.
- Opaque window panes also use exterior-facing culling, preventing reverse-side wall/window rendering from exposing facade textures from inside the shell.
- Roof materials are double-sided so reversed or slope-rotated panel winding cannot make roofs disappear on the Mobile renderer.
- Expanded the mesh smoke test to assert the exterior-only shell triangle budget, roof panel/gable geometry and upward roof-panel normals.
- Texture audit: the only Godot source atlas is a 128×128 PNG (13.5 KB). Runtime surface patterns are generated at 64×64. ETC2/ASTC VRAM import compression is already enabled. No source conversion was made: block-compressed GPU formats are lossy and cannot meet a strict no-quality-loss requirement.
- This change addresses facade/roof visibility; it does not claim to solve full-world generation cost or prove a device FPS increase.

## 2026-12-13 — Streamed-world lifecycle and visibility corrections

- Fixed traffic-signal phase metadata initialization so offsets are assigned before serialization; both 18-signal phase groups are now explicitly verified.
- Persist and restore interaction highlight indicators alongside interaction targets when chunks unload and reload.
- Apply weather updates at zero wetness so streamed asphalt/paving restore their original roughness and specular response after rain ends.
- Advance the traffic-signal clock independently of the loaded signal registry, preserving phase continuity while signal chunks are unloaded.
- Replaced sparse point sampling with conservative AABB-versus-camera-frustum plane testing to prevent partially visible chunks from being unloaded.
- Expanded runtime smoke coverage for frustum edge intersections, marker indicator restoration, dry streamed materials and unloaded traffic-signal clock progression.
- Updated flashlight/road diagnostics to inspect persisted asphalt receiver batches after source road segments are merged and streamed.

## 2026-12-13 — Camera-frustum chunk streaming and restored light registries

- Added a 72 m chunk builder/streamer for merged static geometry and gameplay roots. Each compressed scene is saved and verified by a reload before the original world is released.
- Only chunks whose expanded bounds intersect the camera frustum or fall within the close gameplay safety radius remain instantiated. Off-screen chunks unload with a 14 m hysteresis margin; no more than two chunks are instantiated per 0.2 s update.
- Restore interaction target references, collision shapes, persistent node groups, lamp lights, accent lights, traffic-signal phases and current wet-surface state when a chunk loads again.
- Retain the existing camera-screen light scoring for streetlamps, and apply the same viewport ranking to accent lights and traffic-signal point lights. The Mobile light budget remains unchanged.
- Release temporary source-mesh and generated-LOD caches after chunk scene serialization; shared surface textures/material-library resources remain available.
- Expanded runtime checks for successful chunk serialization, off-screen unload, reload after camera return and camera-visible light selection.

## 2026-12-13 — camera-directed streetlights and thinner rain

- Select the existing Mobile-budget streetlights from the active camera viewport and forward direction, with a player-distance bias. Lamps outside the camera view are disabled.
- Preserve the opaque, two-sided exterior house shells and opaque window panes; no room/interior meshes are created.
- Retain the anti-aliased layered rain shader and make world-space rain streaks thinner and less visually dominant.
- Actual off-screen chunk unloading/reloading is still pending approval to change the static geometry batcher; no memory-reclamation claim is made here.

## 2026-12-13 — Opaque house facades and anti-aliased rain

- Made structural house walls two-sided opaque surfaces so mobile winding/oblique views cannot cull an exterior wall. Windows are explicitly opaque, with no interior geometry or transparent view into the house.
- Replaced the hard-edged cell rain pattern with derivative-smoothed streaks, softer depth layers and restrained screen refraction/highlights. The 3D MultiMesh rainfall, puddles and wet-surface simulation are unchanged.
- Added regression assertions for wall visibility policy, opaque windows and zero interior geometry.

## 2026-12-13 — Layered rain rendering

- Replaced identical hand-drawn screen streaks with a full-screen shader combining distant, middle and foreground rainfall layers, varied droplet lengths, wind drift and subtle screen-space refraction/highlights.
- Preserved the existing 3D Mobile MultiMesh rain field, progressive puddles, wet-surface response and footstep ripples.
- Runtime smoke verifies the rain overlay is backed by the layered shader; visual realism and GPU cost still require handset inspection.

## 2026-12-13 — Restore complete house facades

- Removed window/door cutouts from the structural exterior shell. All four exterior wall planes remain continuous; glass, frames and doors remain separate exterior details.
- Kept back-face culling and the existing low-triangle roof panels, without adding interior wall, ceiling or floor geometry.
- Updated runtime geometry assertions to require the complete four-wall shell (8 triangles) and retain the roof/detail budgets.

## 2026-12-13 — Android area-map close input

- Routed screen-touch events to the area-map close button before blocking input to the underlying HUD; the map now consumes touches while open.
- Replaced the direct close-signal smoke assertion with an Android-style InputEventScreenTouch at the close button's actual global rectangle.

## 2026-12-13 — Sprint, area map and progressive rain

- Added a separate hold-to-sprint control that temporarily triples normal running speed and restores it on release.
- Added a live schematic map of the playable area with the player's current position and facing direction.
- Added screen-space rain streaks to keep drops visible on mobile.
- Puddles now reveal at staggered rates as rain accumulates and gradually fade as the ground dries.
- Added smoke checks for sprint, map tracking, visible rain, progressive puddle reveal and drying.

## 1.13.1 — visible rain, repaired horizon scaling and traffic signals

- Replaced the cull-prone low-density GPU particle rain with a deterministic, animated Mobile MultiMesh rain field: 520 streaks in rain and 760 in storms.
- Added guaranteed puddles beside the initial player route, improved their screen-space reflection pass and enlarged the footstep trigger radius.
- The 80–240 m visibility slider now moves the distant skyline ring and rebuilds its MultiMesh culling bounds as well as changing camera clipping and atmospheric transition distances.
- Raised the player's flashlight aim by 6 degrees through a WorldController-side adapter; the frozen PlayerController remains unchanged.
- Preserved all 36 traffic signal models and their heads outside static batching; smoke tests now verify the housings, three lenses and active emission.
- Extended runtime regression coverage for actual rain transforms, nearby puddles, skyline movement, flashlight aim and visible traffic signal heads.

## 1.13.0 — adjustable visibility and interactive weather

- Added a 80–160 m view-distance slider with a 120 m default; the camera far plane and distance-boundary post-processing follow the selected value.
- Added four selectable weather states: clear, cloudy, rain and storm.
- Rain and storm create mobile-friendly rain particles, make asphalt and paving more reflective, and reveal a generated puddle field with screen-space water reflections.
- Walking through a puddle triggers a short ripple animation; storm mode increases rain density and surface wetness.
- Extended the full-world smoke test to cover weather selection through the Android touch route, wet/dry material restoration, rain intensity and puddle-footstep reactions.

## 1.12.0 — restore city-wide streetlamp ground pools

- Added an explicit MultiMesh custom AABB covering all 224 streetlamp pools and their 12 m footprints. The previous MultiMesh relied on default bounds and could be culled as one object.
- Moved the vertical offset to the MultiMeshInstance3D node so every pool is consistently positioned above the sidewalk, independent of instance transform packing.
- Added runtime checks for the effective world-space height and coverage of all instance transforms by the MultiMesh culling bounds.
- Retained the Mobile light budget, direct floor receiver checks, full-detail residential batching and post-merge texture/UV audits.

## 1.11.9 — enforce the mobile local-light budget

- Inactive streetlamp, accent and traffic-signal OmniLights are now hidden, not merely assigned zero energy. The Mobile renderer receives only the selected local light candidates.
- Runtime smoke tests now verify the exact active/inactive visibility state in both night and daytime conditions.

## 1.11.8 — correct mobile floor lighting and protect building textures

- Raised the street-lamp ground projection above the sidewalk top; the old plane was below the sidewalk surface and was occluded there.
- Added post-merge runtime checks that active streetlamp influence volumes and the player's flashlight beam reach rendered floor receivers, rather than only checking light energy and cull masks.
- Reduced the mobile mesh LOD threshold from 6 px to 2 px. The higher threshold selected simplified meshes too early at the game's camera distance.
- Tagged all residential meshes and excluded their merged batches from LOD simplification, preserving facade texture geometry and terracotta roof UVs.
- Added post-batching checks for plaster, brick and terracotta texture families and authored roof UV coordinates.

## 1.11.7 — restore surface lighting, house textures, detail and seating rules

- Restored the player's flashlight and soft-fill to their established 1.11.5 values. Range, energy, cone width and specular are no longer increased to compensate for missing surface illumination.
- Fixed generic detail materials: the shared pixel-art texture is generated during surface-library initialization before house trim, door frames, window surrounds and other small props are created.
- Restored the dedicated roof UV mapping for terracotta. Roofs use the terracotta atlas tile with authored UV repetition; facade walls keep their world-triplanar plaster/brick mapping.
- Reworked ground receiver profiles around per-pixel Lambert diffuse lighting with restrained, surface-appropriate specular response. Grass uses flat receiver normals; asphalt, paving, kerbs, lane markings and zebra stripes are explicitly registered and retain their light-receiver groups after static batching.
- Removed automatically generated benches from residential house frontages. Eight benches are now created only in clear public-park seating pockets and checked for park bounds, path/plaza, flowerbed and playground clearance.
- Delayed LOD selection to retain visible architectural and street details for longer: viewport threshold lowered from 12 to 6 and merged-batch LOD bias raised to 1.25. World chunk size and mobile batch-count budget are unchanged.
- Expanded runtime checks for the restored flashlight baseline, generic and facade textures, roof UV mapping, merged lane/crosswalk receivers, house detail models and park-only benches.

## 1.11.6 — independent paving texture and stronger mobile surface lighting

- Removed the unverified lower-right atlas quadrant from the sidewalk material path. Paving now always uses its dedicated generated grey slab texture with explicit joints; tests sample its pixels and reject a roof-coloured or grass-coloured replacement.
- Roofs and every textured surface family now allocate independent StandardMaterial3D resources. A roof builder cannot alter a cached generic material or another surface family.
- Set direct-lit world receivers explicitly to per-pixel Lambert shading. Increased asphalt, paving, grass and curb specular response; flattened broad sidewalk/path normals so moving local lights remain legible.
- Increased player flashlight core and soft-fill energy, range, cone width and specular contribution. The two SpotLights remain within Mobile's separate 8-spotlight per-mesh limit.
- Corrected the local-light allocation: Mobile's documented limits are 8 OmniLights plus 8 SpotLights per mesh, not 8 total. The world now allocates six nearby streetlamp OmniLights, one accent and one signal light (eight OmniLights maximum) instead of globally suppressing most nearby lamps.
- Added texel-level paving/roof checks, per-pixel lighting assertions, and separate Omni/Spot budget checks. CI still cannot replace visual validation on the actual Android GPU.

## 1.11.5 — mobile light budget, isolated materials and visible glasses effect

- Fixed the Android Mobile light-overflow regression: the previous setup activated 20 streetlamp OmniLights plus nearby accent lights, exceeding Godot Mobile's eight-OmniLight-per-mesh limit on large merged surfaces. The runtime now caps streetlamp and accent OmniLights at a combined seven, reserving one slot; all 224 lamps retain their independent ground-glow pool.
- Kept material caches isolated: roof materials now duplicate the shared generic base before assigning terracotta, so roof creation cannot mutate a cached generic material used elsewhere.
- Preserved road/sidewalk/curb/receiver semantic groups on merged meshes. The runtime audit now verifies the final merged road uses asphalt and every merged sidewalk uses paving, not merely that the source material profiles exist.
- Made the glasses-off defocus unmistakable and immediate: the blur reaches closer scene geometry, uses a full-strength control value, a stronger screen mip, and a wider blend. Glasses-on still restores the sharp view.
- Added regression tests for the Mobile local-light cap, merged surface texture provenance, generic/roof cache isolation and visible glasses blur.

## 1.11.4 — full-level lighting and placement audit

- Applied one light-receiver material profile to every texture-backed world surface family: asphalt, paving, grass, plaster, terracotta, brick and fabric. This covers parking aprons, hospital access, residential driveways and park paths in addition to main roads.
- Reduced broad-surface normal-map strength to fine micro-detail and retained Lambert diffuse plus controlled Schlick-GGX response. Valid atlas tiles are preserved; generated textures fill missing atlas slots instead of overwriting imported tiles.
- Extended nearby streetlamp OmniLight range from 12 m to 22 m without increasing the 20-light mobile budget; widened the low-cost night ground pool to 12 m.
- Added a full receiver-material census and merged-batch checks for render layer, diffuse and specular consistency.
- Added footprint-aware map placement audits for benches, bins, planters, mailboxes, hydrants, newspaper cabinets, bike racks and park noticeboard. Corrected the park's omitted-road handling, moved the noticeboard off the promenade, moved benches clear of the plaza, shifted flowerbeds away from the perimeter walk and relocated the playground away from secondary walks.
- Tripled each procedural tree's branch/crown component budget from 15 to 45 meshes (18 branches + 27 foliage clusters) and added a runtime count assertion.
- Added stale-source-mesh cleanup validation after static geometry merging. Kept the legacy Android sprite asset source because the current Godot workflow imports those images during export.
- Headless checks validate generated positions, material profiles and mesh cleanup. Actual handset GPU response, visual appearance and sustained FPS still require device-side playtesting.

## 1.11.3 — stable street-light receivers and extended view distance

- Stabilized asphalt and sidewalk flashlight response with explicit Lambert/Schlick-GGX profiles, flat receiver normals and restrained texture normal detail. Material tuning remains scoped to road, sidewalk and curb surfaces rather than changing the generic toon material.
- Registered generated road, sidewalk and curb meshes in dedicated runtime groups. Smoke tests now check real mesh counts/layers and normal-response settings instead of trusting only a material report.
- Increased the mobile camera far plane from 74 m to 80 m and shifted depth blur/haze outward to keep the immediate play area sharp.
- Rebuilt the distant panorama as a colourful low-rise neighbourhood: 144 narrow 1–2-storey buildings with varied pastel facades, roof colours, cornices, doors, balconies and chimneys. Window glow and day/night colour transitions remain active.

## 1.11.2 — surface lighting, colourful living skyline and subsystem extraction

- Restored diffuse and specular light response on asphalt, sidewalks, curbs, lane markings and crosswalk stripes through explicit material profiles. The generic toon material default remains unchanged for props/buildings.
- Extracted texture generation, material creation and surface caches into `WorldSurfaceLibrary`.
- Replaced the fixed muted skyline batches with an isolated `DistantCityPanorama` component: a richer facade/roof palette, greener tree line, rolling hills, day/night darkening and warm windows that illuminate after dusk.
- Extracted camera orbit/follow/projection into `WorldCameraRig` so camera motion and settings no longer live in the world controller.
- Moved target scanning, highlight state and action dispatch into signal-driven `WorldInteractionService`.
- Moved static mesh registration, chunk grouping, LOD creation and deferred merging into `StaticGeometryBatcher`.
- Extracted the world clock, sun/ambient transition, street/accent lights, signal phases and player local-light selection into `WorldDayNightCycle`.
- Reduced `world.gd` from 3,465 lines / 104 functions to 2,596 lines / 87 functions. The remaining procedural world generation and bootstrap responsibilities are documented as separate follow-up refactors; this release does not claim the central controller has been fully eliminated.
- Extended runtime validation for all named road surfaces, daytime/nighttime panorama state, glowing skyline windows, rolling hills and module boundaries.
- Android prototype version 1.11.2, version code 42. Physical-device visual validation remains outstanding.

## 1.11.1 — stable horizon blur, reflective asphalt and closer skyline

- Replaced the directional eight-tap screen blur with a single sample from Godot's generated linear mip chain. This avoids offset-sample shimmer/ghosting and produces conventional soft defocus without the stroboscopic appearance.
- Reduced blur strength: distance falloff now runs from 44 to 68 m, maximum mix is 0.42, and the screen mip level is capped at 1.35. Atmospheric haze is reduced from 0.18 to 0.055 and confined to the far horizon.
- Improved asphalt lighting response: brighter road albedo, lower roughness (0.66), Lambert diffuse plus Schlick-GGX specular. Increased specular contribution from the player flashlight, soft fill and nearby street lamps.
- Strengthened and widened the streetlamp ground-light pools; moved their MultiMesh planes close to the asphalt surface to avoid the previous floating gap. The pool remains a low-cost overlay across the city, with 20 nearby real OmniLights.
- Moved the actual 3D panorama ring from 55 m to 42 m around the player; its radius is now exposed in diagnostics and checked at runtime.
- Runtime checks now reject the old multi-tap blur, verify the mip-sampled blur and its restrained parameters, check asphalt/light specular values, confirm stronger ground pools and verify the nearer skyline radius.
- Android prototype version 1.11.1, version code 41.

## 1.11.0 — real 3D skyline, four-block park and city services

- Removed the old shader-painted skyline. The horizon is now built from actual low-rise 3D buildings in a 360-degree ring: 144 varied facades, separate roofs, 576 window panels and 36 trees, grouped into five MultiMesh batches to limit mobile draw calls.
- Expanded the public park from a single 20 m square to a continuous 60 × 60 m, four-block green. It now has tree groves, intersecting promenades, a central fountain, flower beds, benches and a playground. The two internal streets and central junction were removed so the park is not cut by asphalt.
- Added a two-storey hospital with framed windows, entrance canopy, emergency drop-off, ambulance and visitor parking; added a separate public car park with marked bays, planted islands and low-poly parked cars.
- Added an attached garage, segmented garage door and paved driveway to every generated home. Raised the house height range and added exterior utility/AC details. Street bins and mailboxes favour the side away from the garage.
- Replaced the broad planar house/roof texture coordinates with world-space triplanar mapping and generated repeating plaster and terracotta tile maps. Textures repeat at a consistent scale rather than stretching over the facade or roof.
- Reworked depth defocus to use radial view-space distance. Blur starts at 12 m, reaches its full effect at 54 m, expands to a 58 px sampling radius, and adds stronger but gradual atmospheric perspective over the far band. This is substantially earlier than the previous 32–73 m range.
- Runtime smoke tests now verify actual MultiMesh counts, the removed legacy skyline shader, park footprint and tree count, hospital collision, marked parking bays, parked vehicles, residential garages/driveways, triplanar material settings and the new blur parameters.
- Android prototype version 1.11.0 (version code 40). CI/headless verification cannot replace visual evaluation and frame-rate testing on the target phone.

## 1.10.5 — low-rise landscape, all-street lighting and edge protection

- Replaced the distant tower-heavy silhouette with a landscaped 360° panorama: low houses, varied pitched roofs, a layered tree line and rolling distant ridge; only a few church/school/water-tower landmarks rise modestly above the roofs. Window lights retain a soft halo and fade on progressively through dusk.
- Restored the original default camera pitch to 25°.
- Fixed the all-map street-light presentation: all 224 lanterns glow at night and one additive MultiMesh lays down a soft radial light pool beneath every lamp. Twenty nearest OmniLights still provide real local lighting on the surrounding geometry, while the pooled pass covers the rest of the map in one draw call.
- Added collision-only invisible perimeter walls on all four edges. The player can no longer walk or fall off the playable ground.
- Increased visible model detail: two-storey window courses on larger houses, downpipe clamps, more organic tree branches/crowns and framed street lanterns with braces, collars, bulb cores and finials.
- Distance blur now starts at 32 m and progressively increases both blend strength and sampling radius through 73 m, just before the mobile camera far plane.
- Runtime tests now cover camera pitch, low-rise skyline bands and window glow, all 224 lamp pools, the dynamic-light budget, progressive depth blur and edge-wall ray collision.
- Android prototype version 1.10.5 (version code 39). On-device visual balance and frame pacing still require a handset playtest.

## 1.10.4 — richer skyline, connected chimneys and complete street-lamp coverage

- Rebuilt the 360-degree skyline with four building-height families, more varied widths, roof profiles, facade palettes, balcony bands, rooftop rooms/tanks and antennas. Reduced the night-window blend so the distant glow is softer and less glaring.
- Recalculated every chimney from the actual roof surface for flat, gabled and shed roofs. Stack, cap and opening now share a continuous vertical axis; runtime checks measure roof contact and cap gaps on the generated house population.
- All 224 street-lamp lanterns now use a common night-emission material and visibly switch on across the city instead of appearing to activate only near the player. The nearby dynamic-light budget is raised from four to sixteen OmniLights to improve actual ground illumination without enabling hundreds of real-time lights on mobile.
- Added a subtle breathing-like idle shift to the character sprite. The flashlight source now follows a hand-side anchor computed in the active camera basis, so it remains aligned with the visible hand when the billboard/camera turns.
- Expanded runtime smoke tests for skyline variety and brightness, chimney integrity, all 224 lamps, the mobile local-light budget, idle sway and flashlight hand placement.
- Android prototype version 1.10.4 (version code 38). Actual visual balance and handset performance still require a device playtest.

## 1.10.3 — expose the city horizon in the default camera view

- Reduced the default camera pitch from 25° to 16°. The orthographic/perspective view now includes a real strip of sky above the city instead of aiming entirely below the horizon; camera distance and zoom are unchanged.
- Matched city silhouette heights to this visible angular band: low-rise buildings are the majority, with fewer mid-rise residential blocks and only rare taller buildings. This allows rooflines to appear in the normal city view rather than only when the player reaches the map boundary.
- Retained 360-degree spherical panorama mapping and per-window dusk/night lighting.
- Added a runtime smoke-test guard against a default pitch that would hide the horizon again.

## 1.10.2 — visible low-rise city panorama, night windows and 30-minute time step

- Raised the city panorama in angular sky space and restored spherical 360-degree coordinates, so the skyline is visible in the sky while looking down across the playable city and rotates naturally with the camera.
- Reworked the skyline toward an ordinary residential city: most silhouettes are low-rise houses and 2–4 storey blocks, with fewer mid-rise apartment buildings and only occasional taller buildings. Added varied flat/gabled roof profiles.
- Added independent warm window lights that fade on gradually as the in-game day moves through dusk into night. Building facades and roofs darken at the same time.
- Changed the time-advance button to exactly 30 in-game minutes (0.5 game hours), updated its label and feedback, and widened its touch target for the longer text.
- Runtime smoke tests now verify 360-degree sky coordinates, higher skyline geometry, gradual window lighting, and the exact 30-minute time step.

## 1.10.1 — tiled grass lighting and visible distant skyline

- Replaced the single 296 m city grass render mesh with 36 spatially aligned grass tiles. The continuous ground collision remains unchanged; the compact tile bounds allow nearby local lights to address the ground more reliably on mobile.
- Moved the 96-segment 360-degree city silhouette into the Godot sky background shader. It is no longer clipped by the 74 m camera far plane and adds no world-space draw calls or shadow casters.
- Kept the original sky/day-night gradient and added a day/night tint to the city silhouette. The camera far plane remains 74 m to preserve the mobile rendering budget.
- The initial flashlight transform now points downward before the first physics update. Diagnostics record a completed-world snapshot and a separate flashlight-toggle snapshot, including the active light state and masks.
- Runtime smoke tests now check ground tiling, retained grass lighting response, sky-shader panorama generation and the unchanged mobile far plane.
- CI and script checks cannot confirm the final flashlight response or skyline composition on the target Android GPU. Visual verification on the device is still required.

## 1.10.0 — distant city panorama and reliable mobile controls

- Fixed Android touch handling for the diagnostics-copy, camera-settings and time-step utility buttons. Android touch-to-mouse emulation remains disabled; utility controls now receive explicit screen-touch routing.
- Diagnostics are retained in a bounded in-memory line buffer as well as the flushed private log file. Clipboard copy is verified before the HUD reports success; if the native clipboard backend is unavailable, the session log remains saved.
- Added an exact +30-second in-game clock step. The sun, shadow transform and sky refresh immediately after the step.
- Moved camera pitch, height and perspective sliders into a centered modal settings window. It is closed by default and blocks game controls behind it while open; slider ranges and callbacks are unchanged.
- Matched city grass albedo to the park lawn and slightly strengthened the existing low-energy flashlight edge fill. The 26-degree core beam remains unchanged; world lighting layers, Lambert diffuse response and directional shadows are preserved.
- Added a continuous ground underlay beyond the playable city and a two-row, 360-degree distant urban silhouette built into one vertex-coloured mesh. It adds a layered city horizon without hundreds of additional draw calls or new shadow casters.
- CI now verifies the panorama, extended ground, modal settings default state, Android touch route, exact time step and grass lighting layer/material retention.
- The existing depth-aware boundary blur and glasses-only defocus remain unchanged. Device frame pacing and visual appearance still require runtime log inspection on the target Android phone.

## 1.9.0 — depth-correct blur and runtime diagnostics

- Removed the displaced/ghost image effect entirely. No double vision is generated in either glasses state; glasses OFF adds only depth-aware optical defocus.
- Replaced the hand-written depth conversion with view-space reconstruction through `INV_PROJECTION_MATRIX`. This uses the actual GPU depth buffer for both orthographic and perspective camera modes.
- Always-on boundary blur ramps from 48 to 73 m, immediately before the 74 m camera far plane. A very weak localized haze tint is limited to 59–74 m; global Environment fog remains disabled.
- Removed the daytime white vignette rather than merely reducing its strength.
- Preserved the narrow 26-degree flashlight core and added a softer, wider 42-degree edge-fill cone, sharing the same aiming animation and world render-layer mask.
- Added a one-second runtime diagnostics sampler under `user://diagnostics`. It records startup phases, frame-time averages/maxima, slow/severe frames, FPS, CPU/physics timings, draw calls, render object/primitive counts, memory, player/camera positions, flashlight state/masks, road/grass material modes, day/night state, shadows, LOD and background merge progress.
- Added an in-game **КОПИРОВАТЬ ЛОГ** button. It copies the complete session log to the Android clipboard so it can be pasted into this chat; the original file is retained in the app's private diagnostics folder.
- CI checks depth reconstruction, absence of ghost/double-vision shader paths, removed daytime vignette, flashlight penumbra, and session-log startup events.
- Device FPS and visual appearance still require on-device review; the log is intended to identify the real cause of remaining frame drops or lighting gaps.

## 1.8.0 — smoother startup, shadows, flashlight and far-field optics

- Reduced startup LOD work: only the nearest 96 substantial merged batches receive runtime simplification (512+ triangles). All other near batches keep their original full geometry, and distant chunks are merged in the background without synchronous LOD generation. No scenery is deleted or omitted.
- Distant background batches keep their geometry and shadow casting. The merge remains incremental, with two groups handled per frame.
- Directional sun rotation now updates every rendered frame, while expensive sky/local-light selection remains on its throttled update. This removes the visible 0.35-second stepping in house shadows.
- Explicitly aligned the flashlight light mask with the layer used by grass, asphalt and merged world geometry; added runtime checks for the ground and road diffuse-light response.
- Reduced daytime white vignette strength from 0.42 to 0.055.
- Glasses OFF now prioritizes a softer, closer-sampled defocus blur; the displaced echo is retained at only 0.025 strength. The regular far-boundary blur is always active from 30 to 68 m, with a restrained haze gradient only near the far clip edge (50–72 m); global Environment fog remains disabled.
- Added CI assertions for smooth sun updates, flashlight coverage layers, diffuse road/grass materials, daytime vignette, blur balance and localized haze.
- Automated checks do not replace visual/FPS verification on the target Android device.

## 1.7.1 — correct Godot light masks and tighter initial streaming region

- Corrected the Godot 4 Light3D property to `light_cull_mask` for both the character fill light and directional sun. The player-only colored fill now uses render layer 2 and the sun illuminates layers 1 and 2.
- Reduced the initial static merge radius from 88 m to 78 m, aligned more closely with the 74 m camera far plane. The initial region is merged before control is released; remaining chunks are now merged two at a time per frame to reduce background frame spikes.
- The first full-world smoke run reached playable `WORLD_READY` in 14.76 s, down from 30.99 s in 1.6.2. This is the measured startup of the initial-area approach, not the full background merge time.

## 1.7.0 — restored shadows, supports, focused flashlight and streamed startup

- Static merged building/tree/prop batches cast directional shadows again. The former mobile optimization explicitly disabled casting on every merged batch.
- Street lamp poles, arms, bases and traffic signal supports are excluded from geometric LOD simplification so thin vertical structures remain visible at all distances.
- Narrowed the flashlight cone from 54° to 26° and tuned range/energy for a tighter, more readable beam.
- Strengthened the depth-aware screen blur at the 42–70 m view boundary. Glasses OFF now applies a much stronger depth blur to the environment behind the player while keeping the near player sharp.
- Added a player-only colored fill light that follows the nearest active street lamp, illuminated sign/window or traffic signal. The fill uses the source color and does not illuminate the rest of the world.
- The world now merges the spawn-area chunks first and releases player control while distant chunks are merged incrementally in the background. Startup phase timings are logged separately.
- LOD triangle counts use surface index/vertex arrays instead of allocating flattened face arrays. Tiny merged batches skip runtime LOD generation; larger structures retain geometric LOD.
- CI checks shadow-casting batches, preserved lamp/signal supports, player colored light, strong glasses blur, full background merge and Android export. Device rendering/FPS still requires handset verification.

## 1.6.2 — lower mobile batch count and clip-edge blur

- Increased merged material chunks to 54 m after the 36 m layout still produced 2,910 draw batches. The 54 m grid is measured 1,899 material/chunk batches, below the revised 2,000 budget.
- Disabled origin-based chunk cutoff; large chunk origins could fade nearby edge geometry too early. The camera frustum now performs culling, while the spatial depth shader softens the final 48–69 m view band.
- Increased the viewport LOD threshold and lowered LOD bias so merged geometry switches to reduced triangles earlier, then restores detail as the player approaches.

## 1.6.1 — mobile depth shader and final draw-call pass

- Replaced the unsupported CanvasItem depth-texture shader with a fullscreen spatial quad, which can sample the screen and scene depth on Godot's Mobile renderer. The blur ramp remains 48–69 m and aligns with the chunk visibility fade.
- Increased merged spatial cells to 36 m after the 24 m layout still produced 3,859 material/chunk batches. LOD remains generated from merged meshes, with a stronger early-detail reduction bias.
- The previous full-world run confirmed 33 mailboxes, 23 bins, 18 benches, 15 hydrants, 12 newspaper boxes and 9 bike racks.

## 1.6.0 — mobile draw-call reduction, edge blur, street-life restoration and flashlight

- Replaced mesh/material/chunk MultiMesh grouping with merged static triangle surfaces grouped by material and 24 m spatial cell. The previous city produced thousands of small batches; this targets draw submission overhead directly.
- Generate geometric LOD from merged material/chunk meshes, so detail reduction applies to most static city geometry rather than only a small subset of source meshes. Compact cells restore detail as the player approaches.
- Added an 8 m visibility fade at the view edge and strengthened the depth-driven blur band to 48–69 m. Atmospheric fog remains disabled.
- Reduced 3D internal render scale to 0.68 and reduced active local-light counts and update frequency for mobile.
- Restored street furniture in the frontage strip beside (not on) sidewalks: more benches, bins and mailboxes, plus hydrants, newspaper boxes and bike racks with interactions.
- Widened and lowered the flashlight beam, increased diffuse energy and removed the specular hotspot so it lights grass and paving as well as road surfaces.
- CI checks merged-batch limits, world LOD generation, prop counts, sidewalk clearance, blur range, glasses toggle and Android export.
- CI cannot certify FPS or visual quality on the target phone; device profiling remains required.

## 1.5.0 — streaming-boundary blur, lower mobile draw cost and street-life restoration

- Added a depth-texture-driven blur band from 28 m to 64 m. It operates independently of the glasses switch, so distant geometry is softened before the 73 m chunk cutoff; glasses OFF adds extra far-field blur. The post pass uses five taps instead of the previous nine.
- Restored 36 m spatial MultiMesh chunks. The previous 12 m cells multiplied the number of spatial/material batches and draw submissions. The camera far plane is now 74 m; batches are culled just inside it.
- Increased the projected-size LOD threshold to 8 px, lowered per-batch LOD bias to 0.45 and expanded LOD generation to medium-detail meshes (16+ triangles). Godot switches to lower triangle levels at distance and restores detail as meshes grow on approach.
- Reduced city traffic signals to the central nine junctions, simplified streetlamp models, shared window/sign/sconce glow materials, limited live local lights to eight lamps, six facade/sign lights and four traffic signals, and moved costly day/night light selection to a 0.16 s update cadence.
- Added an 0.8 internal 3D render scale for the mobile GPU; HUD and touch controls retain native display resolution.
- Restored street furniture along building-side frontage areas: benches, bins and mailboxes are placed only when their footprint clears road/kerb/sidewalk corridors and neighboring building bounds. Park benches, planters and bins remain.
- Added inspect targets for mailboxes, bins (open/close lid), planters, selected street lamps and selected windows. Existing fountain, market stalls, benches, noticeboard and church interactions remain.
- Changed grass and park-lawn shading to Lambert diffuse with a reduced normal-map strength. The player flashlight is wider, slightly stronger and aimed lower so its beam lights grass and other ground surfaces, not only asphalt.
- Runtime CI now checks world LOD generation, batch budget, streaming blur uniforms, restored benches/bins/mailboxes and minimum interaction-target count.
- **Limitation:** CI can verify scene construction, scripts, counters and APK export. It cannot measure actual phone GPU frame rate, confirm the visual quality of depth blur, or prove there are no prop overlaps in every camera angle. Those require playtesting on the target phone.

## 1.4.1 — restore original daylight, local LOD batches and working glasses toggle

- Restored the lighting values from pre-fog commit `831d339`: world clock starts at 09:00 and advances at 0.08 game-hours/second; ambient energy 0.08–0.68; exposure 0.76–1.0; direct sun energy 1.35; original daylight/twilight saturation and vignette response are retained.
- Restored the original player flashlight profile from the same pre-fog commit: energy 1.25, range 8.5 m, cone 33°, original mount position and pitch. Fog remains completely disabled.
- Fixed the root cause of nearly invisible LOD: MultiMesh batches were 36×36 m, so Godot selected one LOD for an overly broad AABB. Reduced spatial cells to 12×12 m, enabled a 4 px viewport LOD threshold, lowered the per-batch LOD bias to 0.65, and generate LOD for source meshes with 32+ triangles.
- Fixed the glasses control: ON now disables far DOF completely; OFF enables far DOF at 0.30 blur strength, beginning 6 m beyond the player focus and transitioning over 18 m. The button label now shows `ОЧКИ ВКЛ` / `ОЧКИ ВЫКЛ` so the state is explicit.
- Added a full-world runtime smoke test: waits for `WORLD_READY`, requires LOD meshes to be generated by the actual city, toggles glasses OFF/ON and checks that DOF changes in both directions.
- Android prototype version 1.4.1 (version code 28). CI checks project parsing, mesh LOD generation, complete world initialization and the glasses state transition before APK export.

## 1.4.0 — real mesh LOD and far-field depth blur

- Removed all world distance fog. The scene keeps its normal daylight, materials and atmospheric sky; fog no longer masks object loading.
- Added runtime geometric LOD generation through Godot ImporterMesh for source meshes with at least 96 triangles. Godot receives multiple triangle-reduced index buffers and automatically selects the level from projected screen size as the camera moves.
- Applied a mobile-biased LOD setting (0.75) to spatial MultiMesh batches so distant geometry simplifies earlier, then returns to full detail as it approaches. Tiny box primitives are left alone because simplifying them is not worthwhile.
- Removed the fixed 72 m chunk visibility cutoff. Batches are now culled by the camera frustum/far plane instead of disappearing at a separate distance.
- Enabled native Mobile-renderer far Depth of Field. Blur begins about 22 m beyond the player focus distance and grows smoothly across a 28 m transition, masking the far-field LOD change and final view boundary. The glasses control still adjusts blur strength.
- Added a runtime diagnostic reporting how many source meshes receive LODs, generated levels and lowest-LOD triangle reduction.
- Android prototype version 1.4.0 (version code 27). CI validates script parsing, scene startup and APK export; visual transitions and frame time still require device testing.

## 1.3.2 — visible edge fog, centered chunk culling and balanced flashlight

- Moved depth fog to 20–42 m, so its transition is inside the actual mobile camera view instead of beyond the visible scene. Sun scattering remains disabled: this is a distance mask, not weather.
- Re-centered each 36 m MultiMesh batch at its spatial chunk center. Visibility is now culled at 72 m; with the chunk's 25.5 m maximum radius, the nearest geometry is still at least 4.5 m beyond the full-fog endpoint before the batch disappears.
- Reduced the camera far plane from 104 m to 80 m, leaving a small far-plane buffer after chunk culling and avoiding needless distant rendering.
- Slowed the full day/night cycle to 90 real minutes and retained a noon start. Raised daylight ambient fill to 0.88 and direct sun energy to 1.65; exposure now ranges from 0.82 to 1.05.
- Reduced flashlight energy from 3.0 to 1.35, range from 11 m to 10 m, cone from 46° to 42°, and specular output from 0.70 to 0.35. Road diffuse response remains enabled.
- Android prototype version 1.3.2 (version code 26). CI verifies parsing, scene startup and APK export; final fog/lighting balance still requires visual confirmation on the phone.

## 1.3.1 — дальняя маскировка подгрузки и читаемое дневное освещение

- Перенёс depth fog на дальнюю полосу 58–90 м: рядом с персонажем и на ближайших улицах изображение остаётся чётким, а дальние объекты успевают скрыться до отсечения чанков на 100 м.
- Отключил рассеяние тумана от солнца (`fog_sun_scatter = 0`): эффект используется только как маска глубины, а не как погодная дымка.
- Замедлил полный цикл суток с 5 до 20 минут и установил стартовое время 12:00, чтобы тестовая сцена начиналась при дневном свете.
- Поднял минимальную/дневную заполняющую освещённость и ослабил виньетку, чтобы ночные края и затенённые поверхности не проваливались в почти чёрный цвет.
- Android prototype version 1.3.1 (version code 25). Визуальную плавность границы и реальную яркость необходимо подтвердить на целевом телефоне.

## 1.3.0 — edge-only fog, clear pedestrian paths and flashlight road response

- Moved depth fog from 42–88 m to 82–96 m and matched its tint to the changing sky horizon. The camera far plane is 104 m.
- Set static MultiMesh chunk culling to 100 m, after the fog has reached full strength. The 3 m visibility margin is only hysteresis; the mobile renderer does not support GeometryInstance self-fading, so fog masks the cutoff instead of relying on an unsupported fade mode.
- Moved street lamps from the middle of the 1.55 m sidewalks to the outer edge, beyond the clear walking strip.
- Removed roadside furniture placements that crossed the carriageway or pinched footways. Benches, planters and bins now sit inside the park, outside the cross paths; a placement guard rejects props within the road/curb/sidewalk corridor.
- Replaced the park's placeholder bench meshes with detailed benches while retaining their interactions.
- Changed asphalt from toon-threshold shading to Lambert diffuse with a subtle specular response, so local lights can illuminate the road.
- Raised the flashlight to 3.0 energy, widened its cone to 46 degrees, extended its range to 11 m and aimed it lower to create a visible pool of light ahead of the player.
- Android prototype version 1.3.0 (version code 24). Visual blending, path clearance and flashlight response still require confirmation on the target Android device.

## 1.2.0 — mobile performance, roof UVs and interaction affordance

- Added a dedicated UV-mapped roof material to prevent triplanar projection from rotating the roof tile pattern on different slopes.
- Added brick facades and mono-pitch roofs; existing flat and gabled roof families now have varied pitches.
- Limited active street lamps to the eight nearest and accent lights to six nearest, with stronger local lamp output.
- Added depth fog (42–88 m), a 96 m camera far plane and distance culling for 36 m static chunks.
- Disabled real-time sun shadows and depth-of-field on the mobile preset; static MultiMesh batches no longer cast shadows.
- The inspect button now appears only near a valid object in front of the player; a low-cost emissive ring marks the current target.
- Reverse-facing movement now uses a 35-degree camera pitch.
- Android prototype version 1.2.0 (version code 23). Tecno Camon 50 FPS must still be measured on-device.

## 1.1.0 — material separation and first world interactions

- Fixed the atlas quadrant mapping: the red tile image is now terracotta roof material, the grey surface is paving, and asphalt is a separate generated fine-grain tile.
- Separated material instances by surface type so a shared colour cache can no longer cause a roof/sidewalk/facade texture to overwrite another object using the same tint.
- Added repeating paving slabs, fine asphalt grain and woven canvas textures with low-cost 64×64 generated images and normal maps.
- Applied dedicated plaster, terracotta, paving, asphalt and fabric materials to buildings, roof variants, roads, sidewalks, park paths and the market awning.
- Kept alternative roof shingles in the same terracotta texture family and applied the roof material to the church.
- Added an on-screen inspect action with a 3.6 m facing-aware target search. Fountain jet can be toggled; market stalls, park benches, the noticeboard and church door produce contextual feedback.
- Excluded the fountain jet from static MultiMesh batching so its visibility can change at runtime.
- Added godot/LEVEL_DESIGN.md with an audit, zone plan, 32 micro-details, 20 interactions, reactivity matrix, 12 NPC archetypes, mobile budgets and playtest checklist.
- Android prototype version 1.1.0 (version code 22).
- CI validation and Android export required; verify texture scale, inspect targeting and frame time on the target handset.

## 1.0.0-prototype — safe open-road spawn and collision-ready startup

- Moved the initial player position from (0, 0.1, 0), which is inside the church hall and its full-volume StaticBody3D collider, to the open road junction at (18, 1.15, 18).
- Updated the automatic fall/edge recovery destination to the same safe junction.
- After generating the terrain collider and all world structures, the controller waits two physics frames before enabling the player body. The spawn transform and zero velocity are re-applied after the physics server has registered static colliders.
- Reset physics interpolation on spawn and recovery to prevent stale transforms or interpolation from displaying the player at the previous, fallen location.
- Preserved the MultiMesh instancing path, city geometry, lighting, textures, shadows and player physics dimensions.
- Android prototype version 1.0.0 (version code 21).
- Validation: script parsing, headless startup and APK export; confirm on device that the character appears on the open crossing and remains grounded.



## 2026-12-13 — Rain, traffic signals and visibility corrections

- Decoupled rain streak animation from the optional player-follow reference so the rain field continues to advance during transient player-node unavailability; increased streak size and contrast for mobile visibility.
- Preserved every traffic-signal housing cap and lens visor from static batching, preventing the signal head from being fragmented across distant merged batches.
- Corrected the distant skyline scale baseline to the panorama's actual 42 m build radius, so the visibility slider maps to the intended horizon radius.
- Strengthened runtime smoke coverage to verify rain simulation coordinates and the shared MultiMesh renderer resource. Headless Godot's dummy renderer does not provide a reliable transform-buffer readback, so visual-buffer readback is not used as a smoke-test oracle.


## 2026-12-13 — Deterministic world-generation builders

- Extracted pure spatial plans for city blocks, house indices, tree positions, road segments, streetlamp placements and per-cell seeds.
- Moved mesh/material registration and generation metrics into a typed context.
- Split terrain, city-block orchestration, house/facade construction, vegetation, street furniture/layout validation and local lighting/traffic-signal construction into focused modules.
- Preserved existing layout, ordering, collision and interaction behavior, visual material parameters and node-group metadata.
- Added deterministic planning smoke tests and architecture-boundary assertions to Android CI.

