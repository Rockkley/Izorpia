# IzorpiaRPG

Android game project. The complete source code and game assets are stored in the repository under `game/`.

## Build APK

The **Android APK** GitHub Actions workflow builds a debug APK using JDK 17, Android SDK 35, and Gradle 8.7.

- Open **Actions → Android APK**.
- Download the `IzorpiaRPG-debug-apk` artifact from a successful run.

The source archive was only used for the initial import. The workflow expands it into tracked project files and removes the archive from the current repository tree.
