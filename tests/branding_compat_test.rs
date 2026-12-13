//! Guards the de-vendored wire format: settings written before the branding
//! rename must still deserialize.

use laminar_one::sidereal::ayanamsha::{Ayanamsha, AyanamshaMetadata};
use laminar_one::sidereal::config::SiderealPreset;
use laminar_one::sidereal::reference::ExecutionBackend;

#[test]
fn legacy_ayanamsha_tag_still_deserializes() {
    let a: Ayanamsha = serde_json::from_str(r#"{"kind":"swissEphId","params":1}"#).unwrap();
    assert_eq!(a.preset_id(), 1);

    let a: Ayanamsha = serde_json::from_str(r#"{"kind":"presetId","params":3}"#).unwrap();
    assert_eq!(a.preset_id(), 3);
}

#[test]
fn legacy_metadata_field_still_deserializes() {
    let meta: AyanamshaMetadata = serde_json::from_str(
        r#"{"key":"lahiri","name":"Lahiri","description":"d","source":null,
           "referenceEpoch":null,"referenceOffsetDeg":null,"sweId":1,
           "stellarAnchor":null,"validFrom":null,"validUntil":null}"#,
    )
    .unwrap();
    assert_eq!(meta.preset_id, Some(1));
}

#[test]
fn legacy_preset_and_backend_names_still_deserialize() {
    let p: SiderealPreset = serde_json::from_str(r#""swissEphDefault""#).unwrap();
    assert_eq!(p, SiderealPreset::LegacyDefault);
    let b: ExecutionBackend = serde_json::from_str(r#""swissEphCompat""#).unwrap();
    assert_eq!(b, ExecutionBackend::LegacyCompat);
}
