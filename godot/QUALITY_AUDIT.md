40. **Visible day/night vignette:** the overlay uses ColorRect UV coordinates, with a visible daytime edge wash and stronger nighttime falloff.
41. **Sun-driven player shadow:** the fake unshaded ground ellipse is removed; a shadow-only 3D proxy is illuminated by the directional sun and disappears naturally at night.
42. **Colored night-time town lighting:** 21 street lamps use emissive bulbs, with only the nearest eight OmniLight3D sources active. Windows and shop signs have varied emission colors and cycle-driven intensity.
43. **Illustrated surface textures:** plaster, asphalt, grass and terracotta tiles are loaded from a generated 2×2 texture atlas and assigned to major world surfaces.
44. **Camera pitch range:** the default is 25° and the slider spans 0°–60°.
45. **Reverse-facing return turn:** the reverse-facing animation is mirrored on release to preserve the clockwise visual turn direction.



## 0.2.8 hotfix — Android fullscreen rendering

40. **White-screen regression:** removed the opaque fullscreen shader path that sampled screen/depth textures from a CanvasLayer. The vignette now outputs only a transparent tint/alpha, so it cannot replace the underlying 3D scene with a fullscreen color.
41. **Native Mobile depth of field:** moved blur to CameraAttributesPractical, with near/far DOF enabled and focus distance recalculated from the camera-to-player distance. Godot 4.4.1 documents DOF as supported in the Mobile renderer; glasses toggle changes the blur amount.
42. **Fallback safety:** no full-screen screen-texture sampling remains in the vignette path. The 3D world is rendered independently of the vignette overlay.

Device verification remains required for alpha blending, night vignette strength, DOF performance and focus behavior on the target Android GPU.


## 0.2.7 revision — turn continuity, contact shadow and depth-aware post-processing

36. **Reverse-turn flashlight continuity:** the player maintains a separate interpolated flashlight-facing offset. Toggling reverse-facing eases the beam by 180° over the character turn duration; regular heading turns and gait sway continue to compose with it.
37. **Foot-anchored contact shadow:** the soft ellipse is placed at the player root's foot anchor with a small lift above the terrain render plane, preventing road/sidewalk depth overlap. Its opacity is raised while the original billboard shadow remains disabled.
38. **Camera pitch touch input:** the HUD consumes InputEventScreenTouch and InputEventScreenDrag while a finger is over the pitch panel and maps horizontal position into the 25°–60° range. This avoids relying on mouse-from-touch emulation, which remains disabled to protect multitouch movement controls.
39. **Depth-of-field and vignette:** a fullscreen CanvasItem post-effect samples the scene color mip chain and reversed-Z depth texture. Blur strength follows the depth difference from the player's camera-space depth and is substantially stronger when glasses are disabled. A white daytime edge vignette smoothly expands and darkens to blue-black at night.

Remaining verification: confirm on Android that the Mobile renderer exposes the depth texture to the CanvasItem shader, inspect blur strength on near/far objects, check UI input under simultaneous touch, and verify the foot shadow stays visible on road and sidewalk surfaces. The shader's depth linearization assumes Godot 4 reversed-Z orthographic depth.
# Godot prototype — quality and architecture audit

Date: 2026-12-10  
Scope: all Godot project scripts/settings and the legacy player-control, sprite-rendering and camera paths used as the behavior reference. The legacy application and its release workflow are not modified.

## Findings addressed in this revision

1. **Idle sprite selection:** the port previously displayed a directional walk-atlas frame while idle. The legacy renderer uses the first or last frame of the 180-degree turn atlas for rear/front idle poses. The port now follows that behavior.
2. **Movement animation mapping:** walk and run use the original 24-frame atlases in row-major order, with the correct front/back sheet selected from the facing state. Animation resets when movement starts or the selected action/view changes.
3. **Facing toggle:** the reverse-facing control now plays the original 180-degree transition and blocks movement until the transition completes.
4. **45-degree turns:** while reverse-facing, camera and heading turn in the opposite world-space direction while the sprite animation is mirrored according to the physical button direction.
5. **180-degree turn:** the heading rotates four 45-degree steps in the last explicit turn direction (inverted while reverse-facing), using the original turn animation timing.
6. **Camera framing:** orthographic size is reduced from 20 to 15 and sprite world height is normalized to 1.85 units. At the configured 720p reference viewport this targets roughly the legacy sprite height of 56 × 1.58 ≈ 88 pixels. This is a framing target; device density and aspect ratio can change the on-screen result.
7. **HUD state:** removed a double-toggle path on the flashlight button and made the compass display the current facing direction.
8. **Movement state:** walk/run animation and camera follow use actual post-collision velocity, not only the held input. Holding movement against a wall no longer forces an active walk cycle.
9. **Texture allocation:** per-frame ImageTexture allocation was replaced with AtlasTexture regions referencing the original sprite sheets.
10. **Scene submission / shadows:** static meshes are combined by material and 36-unit spatial chunk; materials are cached. Four-cascade directional shadows were replaced with one orthogonal shadow map, street-light shadows are disabled, and the flashlight has no shadow map.
11. **Camera orbit direction:** the prior Godot port rotated the camera offset in the same world-space direction as the player heading, breaking the legacy camera-relative forward axis. The orbit now counter-rotates, keeping the player moving away from the camera when forward is held and selecting the correct back/front animation sheet.
12. **Simultaneous touch input:** visible UI buttons now have dedicated invisible TouchScreenButton hit areas. Emulated mouse-from-touch is disabled to avoid duplicate input; several TouchScreenButtons can be held at once, allowing walk/run and turn buttons to be pressed with different fingers.
13. **Thumb ergonomics / zoom:** main controls increased from 84 to 110 reference pixels, with wider spacing. Orthographic camera size reduced from 15 to 12 (25% more screen-space character scale), and camera offset shortened proportionally.

14. **Sprite frame stability:** every frame in a given atlas now uses the union of alpha bounds across that sheet. This keeps frame canvas dimensions and horizontal/vertical anchors identical; the prior per-pose crop changed Sprite3D bounds as limbs moved and could make the character visibly shake.
15. **World scale:** residential house width/depth and wall height, door/window dimensions, tree crown/trunk dimensions and lamp pole/bulb dimensions were increased relative to the 1.85-unit player sprite. Collision volumes follow the enlarged house footprint.
16. **Flashlight orientation:** the spotlight's local -Z axis and emitter offset are updated from the interpolated player heading each physics tick, with a 180° facing offset in reverse-facing mode.
17. **Camera zoom:** orthographic size reduced from 12.0 to 9.5 and camera offset shortened while preserving the viewing angle.
18. **Responsive HUD:** control diameter is constrained by viewport height and available width; left and right clusters are anchored to opposite edges, with explicit gaps and independent 180°/flashlight placement. Visible controls and touch hit circles share the same computed geometry.

19. **Closer Godot camera:** orthographic size reduced from 9.5 to 8.2 and camera orbit offset shortened proportionally, retaining the same isometric viewing direction.
20. **Pedestrian environment:** widened street sidewalks to 1.55 units, strengthened curb geometry, and added benches, raised flower planters, waste bins, direction signs and selected shopfront signs. Each new street prop has a static collision volume.
21. **Residual forward-animation jitter:** sprite sheets retain one shared atlas rectangle per animation, but each pose now computes an alpha-weighted torso center from the middle body band. The Sprite3D offset compensates for pose-to-pose shifts in the silhouette caused by arm/leg swing. This is intended to stabilize the visible torso rather than merely fixing frame dimensions.

## Architecture assessment

- The player controller owns movement state, facing state, turn timing and sprite selection.
- The HUD owns touch input presentation and delegates commands to the world/player controllers.
- The world controller owns scene composition, static geometry batching, camera follow and lighting.

This is a meaningful separation from the legacy monolithic Android view, but `world.gd` still has too many responsibilities. The next clean refactor should extract at least `WorldBuilder`, `CameraRig` and `LightingController`, while keeping data/configuration separate from node creation. It is deliberately not mixed into this functional parity/performance fix to reduce regression risk.

The legacy `MainActivity.RpgView` remains a large combined UI/game-loop/rendering class. It is retained untouched as the behavior reference and fallback, rather than changed as part of the Godot migration.

## Remaining verification / known limitations

- GitHub Actions can verify GDScript parsing, scene startup in headless mode and APK export; it cannot certify a target-device FPS.
- No automated gameplay test currently asserts all eight directions, all touch combinations, animation frame order or collision behavior.
- The FPS change must be measured on the actual phone in the same location and camera state before/after. Record average FPS and 1% low over a fixed 60-second route, plus thermal state. Do not treat reduced draw-call count as a measured FPS result.
- On-device checks still required: all eight movement headings in both facing modes, walk/run sprite selection, repeated 45-degree turns while walking and running, 180-degree turn in both modes, three-finger simultaneous touch (walk + turn + optional reverse), wall collision, initial/idle/moving camera framing, thumb reach and sustained frame pacing.

## Quality gates added

CI validates the project with Godot's editor, launches the main scene headlessly to catch runtime script errors during scene setup, then exports the ARM64 Android APK.


## 0.2.4 revision — lighting, grounding and sprite-frame audit

22. **Night visibility:** sky colors and sky energy, ambient color/energy, exposure and color saturation now follow the same solar-elevation curve as direct sunlight. Street-light energy and bulb emission follow the inverse daylight curve; the previous implementation changed only the direct sun and left a bright constant ambient sky. Ambient color updates smoothly each frame; sky radiance updates incrementally once per second at 64×64, with the sun excluded from sky rendering to avoid per-frame cubemap invalidation.
23. **Player grounding:** the vertical billboard sprite no longer casts a long displaced shadow. A small, feathered ground-plane contact shadow tracks the character base and stays independent of the sun direction.
24. **Mobile shadow detail:** directional shadow coverage is restricted to 26 world units around the camera/player instead of 48, while the mobile soft-shadow filter is raised from hard filtering to its low quality level. The sun uses a small angular size and moderate shadow bias.
25. **Reverse-run animation:** only the default forward-facing ("away") atlases use per-frame torso centroid correction. Reverse-facing ("toward") atlases use a constant shared center to avoid frame-to-frame horizontal shifts. Both still use one shared alpha-bounds rectangle per sheet.
26. **Illustrated world shading:** cached 3D materials use Godot's toon diffuse mode, no specular blob and a restrained rim accent. Pixel-art sprite textures remain unshaded and nearest-filtered.

The twenty-minute world clock is a deliberate accelerated game-time scale; the prototype starts at 12:00 to make daytime visual checks repeatable. CI can validate script parsing and scene startup, but cannot confirm whether the contact shadow visually meets the feet, whether the revised reverse run is smooth on device, or whether mobile shadow filtering is acceptable at the target frame rate.


## 0.2.5 revision — character lighting, flashlight rig, camera pitch and pixel materials

27. **Player night shading:** the character's Sprite3D now has `shaded=true`. Godot's SpriteBase3D `shaded` flag allows Light3D nodes in the environment to affect the sprite; nearest texture filtering and alpha-discard remain enabled so its pixel edges are preserved.
28. **Flashlight mount and output:** the emitter is positioned 0.10 units forward at 1.08 units height, instead of 0.28/1.35. Energy is reduced from 3.0 to 1.7; range and cone width are also slightly reduced.
29. **Gait-linked flashlight motion:** the aim update now uses actual movement state and walk/run mode. A low-amplitude oscillation controls yaw, pitch and emitter position; the running frequency/amplitude are higher than walking, and the motion fades out when idle.
30. **Camera pitch control:** camera elevation is now parameterized in degrees (25°–60°, default 36°). The horizontal orbit distance is preserved while the vertical offset is derived from the selected elevation. The HUD exposes an HSlider and live numeric readout.
31. **Pixel-art surface texture:** a generated 8×8 seamless ordered-dither image is attached as the albedo texture to cached procedural materials. Nearest filtering, mipmaps, repeated UVs, toon diffuse shading and restrained rim lighting create a consistent illustrated surface treatment without modifying the source sprite sheets or adding imported texture assets.

Remaining device checks: confirm the lit player is dark enough at night but readable in the moving flashlight cone; confirm no light leaks through geometry; compare flashlight sway at walk/run and stop/start; test slider access with touch controls on narrow screens; assess whether the dither pattern scale looks like pixel-art texture rather than noise, and verify the extra albedo sampling does not cause unacceptable frame-time regression.


## 0.2.6 revision — player night tint, flashlight attachment and surface texel scale

32. **Player dark adaptation:** the Sprite3D stays in shaded mode and receives scene lighting/shadows. A world-daylight-driven cool albedo tint now suppresses its apparent brightness at night, instead of relying only on ambient illumination settings. This avoids an unlit-looking bright character against the night scene.
33. **Flashlight mount:** the SpotLight3D origin is at the sprite torso center (0.025 units forward, 0.92 units high). Energy and range are reduced; the beam angle is slightly wider. Walk/run sway now has meaningful angular and positional movement, with a stronger/faster run cycle and smooth decay at idle.
34. **Pixel-art materials:** the procedural 8×8 dither tile uses expanded 2×2 Bayer cells, a stronger but bounded grayscale ramp, strict nearest filtering and fewer UV repeats. The intent is visible, coarse pixel clusters rather than high-frequency surface noise. Toon diffuse shading remains active.
35. **Camera pitch UI:** the existing top-center slider and numeric degree readout are retained unchanged.

The albedo tint is a controlled night adaptation, not a replacement for actual shadow reception. The sprite remains a shaded 3D surface; direct lights can still illuminate it. Verify that the flashlight beam reaches the character's feet/body in the desired way and that the night tint does not crush sprite detail on the target display.


## 0.3.0 follow-up validation
46. **Vignette readability:** daytime edge wash increased and night falloff broadened; verify on low-brightness Android displays.
47. **Player shadow:** flattened shadow-only ground caster follows the sun and is hidden when daylight is near zero; inspect sunrise/sunset and confirm no grey night mark.
48. **Street-light density:** increased from 21 to 33 lamp posts; only the eight nearest point lights are enabled to control mobile lighting cost.
49. **Camera pitch:** default 25°, adjustable from 0° through 60°.
50. **Reverse-facing turn:** exit animation is horizontally mirrored relative to entry.


## 0.3.1 revision notes

46. **Android flashlight input:** the “СВЕТ” control is handled through direct screen-touch hit testing because mouse-from-touch emulation is disabled for reliable multitouch movement. Its visual toggle is synchronized from the actual flashlight state.
47. **Surface texture mapping:** textured surfaces use world-space triplanar projection at a shared scale, preventing large surfaces from stretching one texture cell across the entire mesh.
48. **Player shadow placement:** the shadow-only capsule spans the character's body height and has its bottom positioned above the road/sidewalk render surface. Directional-light normal bias is reduced to retain the projected shadow close to the player's feet.
49. **Streetlamp illumination:** the active local-light budget increases to 12 nearby lamps, while each source uses 0.55 energy, 9-unit range and increased attenuation for softer, more localized illumination.
50. **Verification:** CI checks parsing, scene startup and Android export. Final visual quality and touch interaction must be checked on the target Android device.


## 0.4.0 revision notes

51. **Camera controls:** separate touch sliders control pitch (0–65 degrees), camera vertical offset (-1.5 to +4.0 m), and perspective strength (0–100%). Orthographic remains the zero-perspective endpoint.
52. **Window/sign illumination:** house facades receive nearby coloured OmniLight3D sources; market and shop signs receive local lights. The six closest accent lights are enabled at night.
53. **Intersection geometry:** north-south corridors remain continuous; east-west road, curb and sidewalk meshes are segmented before each crossing so no same-depth meshes overlap. Road markings are omitted inside junction clearance zones.
54. **Streetlamp placement:** 48 lamps are generated at sidewalk mid-block positions. Only twelve nearest lamps illuminate the environment at a time.
55. **Texture relief and stability:** material tiles generate mipmaps plus bump-derived normal maps. Nearest-with-mipmap filtering reduces distant pixel shimmer; world-space triplanar mapping keeps consistent texture density. The normal map is a lighting illusion, not extra geometry.
56. **Device testing:** verify touch controls, perspective range, window/sign light radius, normal-map strength, intersection seams and mobile frame rate on the target Android device.


## 0.5.0 environment model pass

57. **Architecture:** houses now have layered masonry trim, corner quoins, framed glazing, shutters/louvres, inset doors, projecting balconies, roof shingle meshes, ridge caps and shop awnings.
58. **Roof silhouette:** gable panels slope upward toward the central ridge with visible tile plates and ridge caps.
59. **Vegetation:** trees use faceted trunks, branches and multi-cluster canopies with several foliage tones; park and street trees share one model builder.
60. **Street props:** streetlights have lantern housings, collars, braces and finials; benches use separate timber slats and metal supports; bins and planters have visible structure.
61. **Mobile performance:** static additions remain in the existing material/chunk batching pass; point lights and character remain separate.
62. **Device testing:** inspect facades, collision clearances, roof surfaces, lamp orientation and frame rate on the target Android device.


## 0.6.0 traffic, lighting and pedestrian clearance pass

63. **Crosswalks:** zebra markings are generated for all four approaches of the nine junctions, using separate raised bars above asphalt.
64. **Traffic signals:** four three-aspect signal assemblies per intersection cycle red/amber/green in alternating phases. Active lenses have coloured local light sources; only the nearest eight traffic light sources are enabled.
65. **Streetlamp intensity:** local-light energy increased from 0.48 to 1.65, range from 8.8 to 12.8 and the active nearby lamp budget to sixteen.
66. **Window/sign lighting:** restored actual local point lights outside house windows and increased their energy/range. The active façade/sign light budget rises from six to fourteen.
67. **Pedestrian clearance:** lamps, benches, bins, planters and wayfinding signs shifted toward the outer/building-side edges; the target clear walking strip is about one metre.
68. **Flashlight motion:** an enabled beam has a small breathing sway at rest; entry and exit of reverse-facing mode both advance the light by a positive 180 degrees.
69. **Verification:** inspect crosswalk coverage, signal timing, actual light spread, walking clearance, idle torch sway, both turn directions and mobile FPS on Android hardware.


## 0.7.0 expanded city and visual pass

70. **City footprint:** increased from 132 × 132 m to 296 × 296 m, approximately 5.03× land area, preserving 36 m block spacing and the 1.85 m character sprite scale.
71. **Road network:** road/sidewalk/curb segments are generated around every crossing using a common grid helper. The expanded town has an 8 × 8 junction layout.
72. **Building density and variation:** ordinary blocks now receive three or four independent buildings. Dimensions, height, rotation, roof silhouette and facade palette vary across a larger deterministic set.
73. **Roof closure:** gabled houses receive closed triangular end meshes; flat-roof houses use continuous decks and perimeter parapets. Inspect for gaps from every roof-side camera angle.
74. **Window light placement:** replaced two central facade lights with four individual pane-aligned local sources per building, each located immediately outside the corresponding glass.
75. **Reverse camera height:** while moving in reverse-facing mode the camera smoothly targets a 3.0 m vertical offset. Forward mode preserves the previous pitch-derived height and manual offset.
76. **Glasses transition:** blur amount and near/far depth-of-field distances interpolate together with a fast exponential transition (22/s).
77. **Device validation:** inspect route length/navigation, roof gaps, individual window glow, reverse camera height, glasses transitions and FPS/thermal performance on the target phone.


## 0.8.0 startup and runtime optimization audit

78. Startup is now progressive: the HUD is created before the town, and geometry generation yields between terrain passes, individual lots, tree groups, lamp groups, signal groups and static batches.
79. Player sprite-sheet decoding is deferred until the loading overlay is visible; each atlas is divided into row-sized work units with a frame yield.
80. Thousands of box primitives now share one unit BoxMesh resource. Per-instance scale preserves the original dimensions and world-space material projection before static batching.
81. Traffic signals use shared emission materials for the two synchronized phases and a shared lens-sphere mesh, reducing duplicate resource creation without merging independent phase states.
82. The loading overlay reports the active generation phase and progress; the HUD displays smoothed FPS and frame time after launch.
83. Existing static batch size, city geometry, materials, textures, active light budgets and shadow settings are unchanged.
84. CI cannot measure real cold-start time, frame pacing, thermal throttling or memory use on the target Android device. Those require an install-and-launch test on that device.


## 0.9.0 geometry instancing and recovery

86. **Static geometry path:** removed the SurfaceTool vertex append/commit loop from startup. Primitive meshes are canonicalized by stored shape properties, then identical mesh/material pairs are instanced in 36 m spatial chunks using MultiMeshInstance3D.
87. **Visual preservation:** no detail mesh is deleted or downscaled. Per-instance transforms preserve node position, rotation and scale. Per-instance material overrides and shadow casting remain enabled. MultiMesh bounds are padded around each chunk for roof/tree overhangs.
88. **Player startup race:** physics is now left disabled after sprite-sheet initialization. WorldController enables the player only after terrain collision and the entire playable scene are constructed.
89. **Fall recovery:** when Y drops below -4 m or horizontal position exceeds the 158 m playable boundary, the controller resets position to (0, 1.15, 0), velocity, movement buttons and turn state.
90. **Verification limitation:** headless startup and APK export cannot prove target-GPU MultiMesh rendering/culling or device performance. Confirm material appearance, shadows, chunk-edge culling and forced-fall recovery on Android.


## 1.0.0 safe spawn audit

91. **Initial spawn location:** changed from the church footprint at world origin to the open road intersection (18, 1.15, 18). The church hall has a full solid box collider extending across its interior; it is not a walk-through structure.
92. **Respawn consistency:** player recovery now uses the exact same safe road-intersection coordinate and resets physics interpolation before continuing.
93. **Physics-server readiness:** after scene construction, wait for two physics frames before starting CharacterBody3D physics; reapply spawn position and zero velocity once static colliders are registered.
94. **Device verification:** confirm the spawn point is visually clear, player settles onto the road, and forced-fall recovery returns to that location without repeating.


## 1.2.0 audit\n\n95. **Roof UV stability:** dedicated UV material avoids triplanar projection on sloped roof faces.\n96. **Architectural variety:** brick facades, flat/gabled/mono-pitch roof silhouettes and varied roof pitch.\n97. **Mobile rendering:** 96 m far plane, 42–88 m fog, 90 m chunk culling, disabled sun shadows/DOF and static batch shadows.\n98. **Interaction affordance:** proximity-gated inspect control and target ring.\n99. **Reverse camera:** 35-degree pitch while moving backward.\n\n## 1.1.0 material and interaction verification

95. **Atlas semantic mapping:** atlas top-right is the red terracotta roof tile, bottom-right is the grey paving surface. These are no longer bound as asphalt/roof in reverse.
96. **Separate surface materials:** plaster, roof, asphalt, paving, grass and fabric use a surface-aware cache key. Applying paving can no longer mutate a cached plaster material sharing the same albedo tint.
97. **Asphalt distinction:** roads use their own fine-grain periodic 64×64 texture rather than roof shingles.
98. **Sidewalk distinction:** sidewalks and park paths use staggered stone-slab joints, not plaster.
99. **Roof-family consistency:** roof decks and alternate shingles all use terracotta; church roof uses the same texture family with a cooler dark tint.
100. **First interaction pass:** HUD inspect action selects a nearby target in front of the player; fountain jet stays as a dynamic mesh outside static MultiMesh batching.
101. **Interaction marker budget:** only a small set of invisible Node3D markers is added; they do not add render draw calls or physics shapes.
102. **Remaining content:** full NPC movement/schedules, weather state and dynamic city-wide social consequences are specified in LEVEL_DESIGN.md but are not claimed as implemented.



## 1.3.0 audit

103. **Fog boundary:** depth fog starts at 20 m and reaches full strength at 42 m; sun scattering is disabled and the camera far plane is 80 m.
104. **Streaming transition:** each 36 m MultiMesh batch is positioned at its chunk center and culled at 72 m. The 25.5 m chunk radius leaves at least 4.5 m between the full-fog endpoint and the nearest geometry at cull time; the 3 m visibility margin is hysteresis only on Mobile.
105. **Pedestrian routes:** large planters, bins, benches and the noticeboard are placed inside the park rather than on road/sidewalk coordinates. A guard rejects street furniture within 1 m of the defined road/curb/sidewalk corridor.
106. **Street lamps:** posts are shifted beyond the sidewalk's outer boundary, retaining a continuous central walking strip.
107. **Flashlight:** stronger, wider and lower-aimed SpotLight3D; road material uses Lambert diffuse response and a subtle specular component.
108. **Validation limitation:** headless CI can catch script/resource errors and export the APK, but cannot visually prove that the fog fade hides all pop-in, that every pedestrian route is clear, or that the flashlight hotspot is visible on the target GPU. Those checks still require in-device playtesting.
109. **Daylight duration:** the world clock runs a complete 24-hour cycle in 90 real minutes and starts at noon.
110. **Ambient readability:** ambient energy ranges from 0.16 at night to 0.88 in daylight; direct sun energy is 1.65 and exposure ranges from 0.82 to 1.05.
111. **Night edge treatment:** the fullscreen vignette remains a subtle peripheral night effect rather than a scene-wide darkening pass.
112. **Flashlight balance:** energy 1.35, range 10 m, cone 42° and specular output 0.35; Lambert road response remains enabled to preserve a visible but controlled ground pool.


## 1.4.0 LOD and far-field audit

- **Distance fog:** disabled. No fog color or fog density is used to hide scene streaming.
- **Geometry LOD:** dense source meshes (96+ triangles) are converted through ImporterMesh and receive generated triangle-reduced index buffers. The engine selects mesh LODs from projected screen size; `lod_bias = 0.75` favors lower detail earlier on mobile.
- **MultiMesh spatial grouping:** 36 m batches remain spatially separated, so a single LOD decision is limited to a compact area rather than the entire town.
- **Culling:** fixed visibility-range end was removed. Camera frustum and the 80 m camera far plane now govern visibility.
- **Far blur:** native CameraAttributesPractical far DOF is enabled for the Mobile renderer. Focus follows the player; blur starts 22 m beyond focus and scales over 28 m. The glasses toggle controls blur amount.
- **Diagnostics:** startup log reports generated LOD mesh/level counts and lowest-LOD triangle reduction. Device-side visual and FPS validation remains required.


## 1.4.1 lighting, LOD and glasses verification

- **Lighting baseline:** restored from pre-fog commit `831d339311c56213c88249c0ea544cfda4844163`: start clock 09:00, day-cycle rate 0.08 game-hours/second, ambient energy 0.08–0.68, exposure 0.76–1.0, sun energy 1.35, original vignette values.
- **Flashlight baseline:** energy 1.25, range 8.5 m, cone 33°, original height/aim transform.
- **No fog:** both `Environment.fog_enabled` and `fog_depth_enabled` remain false.
- **Local LOD:** spatial MultiMesh cells 12 m; viewport mesh LOD threshold 4 px; `lod_bias` 0.65; generation applies to source meshes with at least 32 triangles.
- **Glasses:** ON disables far DOF and sets blur to zero; OFF enables far DOF with amount 0.30, starting 6 m beyond focus and transitioning over 18 m.
- **Runtime validation:** the CI loads the complete main scene, waits for `WORLD_READY`, verifies nonzero generated LOD mesh count, and toggles CameraAttributes DOF OFF/ON with assertions.
