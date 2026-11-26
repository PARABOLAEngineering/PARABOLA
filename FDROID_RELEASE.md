# F-Droid & Pure-FOSS Android Release Guide

PARABOLA is **100% pure-FOSS** in Git under application ID **`org.deptoftheunseen.PARABOLA`**, with zero proprietary ad SDKs, Google Play Services, or telemetry libraries anywhere in the repository or release builds.

## 1. How F-Droid / Pure-FOSS Release Builds Work

1. The checked-in tree in `flutter_ui/` (`pubspec.yaml`, `AndroidManifest.xml`, `build.gradle.kts`) is canonical pure-FOSS out of the box and preserves all assets (`assets/knowledge/nasa/`, `assets/knowledge/sabian/`, `assets/ebooks/`), `CHANGE_WIFI_MULTICAST_STATE`, EPUB/PDF/HTML `<queries>`, and `@xml/network_security_config`.
2. [`scripts/build_android_apk.sh`](scripts/build_android_apk.sh) builds pure-FOSS split APKs by default, and accepts `--fdroid --unsigned --abis arm64-v8a` for deterministic unsigned F-Droid verification.
3. During F-Droid's `rm:` step in [`fdroid/org.deptoftheunseen.PARABOLA.yml`](fdroid/org.deptoftheunseen.PARABOLA.yml), prebuilt binaries (`dist`, `location.soa.bin`, `jniLibs`, `ephe_blob.bin`, `list.zip`, `windows/prebuilt`) are purged before scanning.
4. [`build.rs`](build.rs) deterministically regenerates `location.soa.bin` in `OUT_DIR` directly from plain-text `location.tsv` during Cargo compilation, and `pack_ephe.py` packs `ephe_blob.bin` from `.se1` sources.

## 2. Building Locally & Auditing the F-Droid APK

```bash
# Build pure-FOSS unsigned release APK (arm64-v8a) and restore store tree afterward
./scripts/build_android_apk.sh --fdroid --unsigned --abis arm64-v8a

# Run full source + fastlane + APK manifest/DEX compliance audit
./scripts/verify_release_readiness.sh --apk dist/fdroid/org.deptoftheunseen.PARABOLA-fdroid-arm64-v8a-release.apk
```

Outputs are written to `dist/fdroid/`:
- `org.deptoftheunseen.PARABOLA-fdroid-arm64-v8a-release.apk`
- `SHA256SUMS.txt`

## 3. Production Store Signing (GitHub Releases / Play)

Never commit keystores or `key.properties` (both are ignored in [`.gitignore`](.gitignore)). PARABOLA **refuses silent debug-keystore fallback** on release builds; to sign a release APK/AAB for direct GitHub distribution or store uploads, either:

- Create `flutter_ui/android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`), **or**
- Export `PARABOLA_KEYSTORE_PATH`, `PARABOLA_KEYSTORE_PASSWORD`, `PARABOLA_KEY_ALIAS`, and `PARABOLA_KEY_PASSWORD`.

Pass `--unsigned` (or `-PparabolaUnsignedRelease=true`) when producing unsigned F-Droid / verification APKs. Without `--fdroid`, `./scripts/build_android_apk.sh` builds pure-FOSS signed split APKs into `dist/android-signed/`.

## 4. Submitting to F-Droid (`fdroiddata`)

1. Ensure `core_rust_rewrite/LaminarOne` changes are pushed to a public HTTPS commit matching the submodule SHA in Git, and verify `Repo:`, `SourceCode:`, and `IssueTracker:` URLs in [`fdroid/org.deptoftheunseen.PARABOLA.yml`](fdroid/org.deptoftheunseen.PARABOLA.yml) match your public GitHub repository.
2. Tag the release cleanly on GitHub (e.g., `git tag -s v1.0.0 && git push origin v1.0.0`).
3. Verify Fastlane assets under [`fastlane/metadata/android/en-US/`](fastlane/metadata/android/en-US/title.txt) (`icon.png` 512x512 RGBA PNG, `short_description.txt` <= 80 chars, `changelogs/1.txt` <= 500 chars) are committed on the tagged commit.
4. Copy [`fdroid/org.deptoftheunseen.PARABOLA.yml`](fdroid/org.deptoftheunseen.PARABOLA.yml) into `metadata/org.deptoftheunseen.PARABOLA.yml` in a fork of `fdroid/fdroiddata`, run `fdroid lint org.deptoftheunseen.PARABOLA` and `fdroid build -v org.deptoftheunseen.PARABOLA`, and open an MR!
   - *Multi-ABI tip*: To ship separate `armeabi-v7a` / `x86_64` APKs via F-Droid with unique `versionCode`s, add extra entries under `Builds:` passing `--version-code 2 --abis armeabi-v7a`, etc.

## 5. Privacy Pre-Push Check

Run `./scripts/verify_release_readiness.sh` before every push or tag to confirm zero personal `PARABOLA_VAULT/` files, scratch charts, credentials, or keystores are tracked in `git ls-files`.
