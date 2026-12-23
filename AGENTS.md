# Block The Junk: agent rules

Block The Junk is one product on two platforms: the iPhone app (repo root, `project.yml`) and the Android app (`android/`). Both use the server in `server/`.

## Keep iOS and Android in sync

- **Features:** every user-facing change is built for both apps in the same branch. When one platform can't do it, add the reason to `docs/platform-parity.md`. Update that table in every feature change.
- **Versions:** `MARKETING_VERSION` in `project.yml` and `versionName` in `android/app/build.gradle.kts` always match. The iOS build number and Android `versionCode` each go up by one on every store upload.
- **Releases:** TestFlight and Play internal testing go out together, and so do App Store and Play production. Never ship one store alone unless the owner says so.
- **Release notes:** `release-notes/next.md` covers both apps and always has a Changelog section. Mark lines for one platform `(iOS)` or `(Android)`.
- **Hand-backs:** run the iOS tests and `./gradlew testReleaseUnitTest lintRelease` in `android/` before `sk-ship`, and name both in `--tests`.
