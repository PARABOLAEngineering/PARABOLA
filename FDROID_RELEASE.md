# F-Droid Release Guide

PARABOLA is published on F-Droid as **`org.deptoftheunseen.PARABOLA`**. The
recipe lives in [`fdroid/org.deptoftheunseen.PARABOLA.yml`](fdroid/org.deptoftheunseen.PARABOLA.yml);
store text and images live in [`fastlane/metadata/android/`](fastlane/metadata/android/),
which F-Droid reads from the tagged commit.

## What the F-Droid build does

From a fresh clone of the tag, F-Droid:

1. Deletes the desktop/iOS/web trees it does not need (`rm:`).
2. Installs Debian's `rustup`, pins Rust **1.100.0**, adds the
   `aarch64-linux-android` target and fetches crates (`cargo fetch --locked`).
3. Runs `flutter pub get --enforce-lockfile` with Flutter **3.50.1** (srclib)
   into `flutter_ui/.pub-cache`, which is deleted before the source scan.
4. Downloads the packed ephemeris with
   [`scripts/fetch_ephemeris_blob.sh`](scripts/fetch_ephemeris_blob.sh),
   which refuses any file whose SHA-256 differs from
   [`core/LaminarOne/ephe/EPHE_SOURCE`](core/LaminarOne/ephe/EPHE_SOURCE).
   It is public-domain NASA/JPL and USNO data in PARABOLA's own clean-room
   format; regenerating it takes ~4 GB of JPL kernels
   (`core/LaminarOne/pack_de441.rs`, `pack_ephe.py`), which F-Droid's build
   server cannot fetch.
5. Builds one unsigned arm64-v8a APK with
   `scripts/build_android_apk.sh --fdroid --version-code N`, giving versionCode `2000 + N`;
   F-Droid signs it with its own key.

The app declares the **NonFreeNet** anti-feature for its two optional
services: Google Drive backup and the Gemini assistant (user's own key).
There are no Google Play Services, Firebase, ML Kit, ads or analytics.

## Releasing a version

1. **Version:** set `version: X.Y.Z+N` in `flutter_ui/pubspec.yaml`.
   It must go up every release. The arm64 APK's versionCode is `2000 + N`
   (Flutter's per-ABI split numbering, as in the GitHub APKs); the recipe's
   `VercodeOperation` does that sum.
2. **Changelog:** add `fastlane/metadata/android/en-US/changelogs/<2000+N>.txt`
   (500 characters at most).
3. **Ephemeris (only when the data changed):**
   `scripts/publish_ephemeris_release.sh ephemeris-mobile-<k>` packs the
   mobile profile, uploads it as a GitHub release asset and rewrites
   `EPHE_SOURCE`; commit that file.
4. **Tag:** `git tag -s vX.Y.Z && git push origin vX.Y.Z`. After the first
   release, F-Droid's checkupdates finds new `v*` tags and adds the build
   entries itself.

## First submission

1. Publish the ephemeris asset pinned in `EPHE_SOURCE` (step 3 above, with
   tag `ephemeris-mobile-1`; the pin already matches today's blob).
2. Tag `v1.0.0` with `pubspec.yaml` at `1.0.0+1`.
3. Fork <https://gitlab.com/fdroid/fdroiddata>, copy the recipe to
   `metadata/org.deptoftheunseen.PARABOLA.yml`, run
   `fdroid lint org.deptoftheunseen.PARABOLA`, `fdroid rewritemeta` and,
   if you have a build VM, `fdroid build -v -l org.deptoftheunseen.PARABOLA`,
   then open a merge request with the *App inclusion* template.
4. Expect the reviewers to ask about the downloaded ephemeris (step 4 above):
   point them to `CLEANROOM_PROVENANCE.md` and the packing tools.

## Checking locally

```bash
# Same build the recipe runs (unsigned, arm64-v8a, mobile ephemeris)
./scripts/fetch_ephemeris_blob.sh
./scripts/build_android_apk.sh --fdroid --unsigned --abis arm64-v8a --profile mobile --version-code 1

# Source, fastlane and APK checks
./scripts/verify_release_readiness.sh --apk dist/fdroid/org.deptoftheunseen.PARABOLA-fdroid-arm64-v8a-*-release.apk
```

## Signed builds outside F-Droid

Never commit keystores or `key.properties`. Release builds refuse to fall
back to the debug key: create `flutter_ui/android/key.properties`
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) or export
`PARABOLA_KEYSTORE_PATH`, `PARABOLA_KEYSTORE_PASSWORD`, `PARABOLA_KEY_ALIAS`
and `PARABOLA_KEY_PASSWORD`. Without `--fdroid`,
`./scripts/build_android_apk.sh` writes signed split APKs to
`dist/android-signed/`.
