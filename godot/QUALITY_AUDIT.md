# Full level lighting and placement audit — 1.11.4

## Scope
The playable Godot level is generated procedurally by `WorldController`. The legacy Android renderer is not the active scene, but its character sprite PNGs remain an input to the Godot Android workflow and must not be removed as build debris.

## Findings corrected
- Texture-backed materials inherited TOON diffuse and disabled specular from the generic stylized material cache unless a particular builder overrode them. This caused inconsistent light response across road, sidewalk, park paths, parking, hospital access, residential driveways and roof tiles.
- The atlas loader sliced four texture families and then unconditionally replaced them with procedural images. It now retains valid atlas tiles and generates only missing texture families.
- Street-furniture checks used only each prop's pivot and treated removed park streets as active roads. They now account for rotated footprints and the actual road-segment list.
- Park noticeboard, flowerbeds, playground and benches were moved to clear the promenades, perimeter walk and central plaza.
- Nearby lamp radius was shorter than the nominal 36 m spacing between post positions. It now reaches the midpoint without increasing the 20-light mobile budget.

## Automated coverage
- Count every texture-backed receiver mesh at generation time and reject missing Lambert / specular profiles.
- Validate merged receiver batches still use render layer 1 and the standardized material profile.
- Validate furniture footprints against road, curb, sidewalk, park promenades/plaza, playable bounds and neighboring house footprints.
- Check exactly 45 tree branch/foliage components per procedural tree (3× the previous 15-component budget).
- Check mergeable source meshes are removed after static batching; only explicitly protected runtime meshes may remain.

## Limitations
Headless CI validates generated coordinates, material settings, layer masks, cleanup logic and APK export. It cannot reproduce the user's Android GPU, guarantee visual light falloff, or measure frame pacing, thermals or long-session FPS. A device session still needs visual inspection and log-based performance measurements.
