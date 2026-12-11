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

