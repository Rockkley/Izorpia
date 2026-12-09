# IzorpiaRPG — source update

This source snapshot adds a four-sided rectangular building to the world.

## Change
- Building footprint: world coordinates X=3.5..7.5, Z=7.5..11.5.
- Four wall faces are separate depth-sorted entities, so their draw order follows the camera projection.
- The player cannot cross the outer walls.
- Random trees and rocks are suppressed inside the footprint.

## Build environment note
The supplied source archive contains `build.gradle` but no Gradle wrapper, root `settings.gradle`, Android SDK, or the custom `work/ecjjavac.exe` compiler referenced by that Gradle file. This environment also has no installed Android SDK/Gradle and cannot reach the Android package repositories. Therefore an updated APK cannot be compiled or honestly supplied from these files in this session.
