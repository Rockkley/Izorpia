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
