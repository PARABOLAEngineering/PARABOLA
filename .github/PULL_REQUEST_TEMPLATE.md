## Summary
<!-- Concise description of changes and which layer(s) are touched (Laminar One / Aphelion Intent Bus / CLI / Flutter GUI / Packaging). -->

## Checklist
- [ ] All new functions register clean commands on the Aphelion Intent Bus (`src/intent.rs`) and expose CLI parity where applicable
- [ ] Pure-FOSS / Google-free `--fdroid` isolation preserved (zero proprietary SDKs or GMS dependencies in shared Kotlin/Dart files)
- [ ] No personal `PARABOLA_VAULT/`, keystore, or credential files staged
- [ ] Ran `PARABOLA_REBUILD_LOCATION_SOA=1 cargo test --workspace --quiet`
- [ ] Ran `flutter analyze --no-pub --no-fatal-infos lib test` and `flutter test --no-pub`
- [ ] Ran `./scripts/verify_release_readiness.sh`
