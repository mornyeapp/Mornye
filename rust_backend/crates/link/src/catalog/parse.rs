//! NDJSON export lines (contract section 5). Fields are lenient: unknown
//! keys are ignored, nulls and values of the wrong type read as absent, and
//! numbers may arrive as strings.

use serde::{Deserialize, Deserializer};
use serde_json::Value;

/// The export format this reader understands.
const CATALOG_VERSION: u64 = 1;

/// Line 1 of the export.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct Header {
    pub(super) generated_ms: i64,
    pub(super) count: usize,
}

pub(super) fn header(line: &[u8]) -> Result<Header, String> {
    let value: Value = serde_json::from_slice(line)
        .map_err(|error| format!("catalog header is not valid JSON: {error}"))?;
    let object = value
        .as_object()
        .ok_or("catalog header must be a JSON object")?;
    match object.get("catalogVersion").and_then(Value::as_u64) {
        Some(CATALOG_VERSION) => {}
        Some(other) => return Err(format!("unsupported catalog version {other}")),
        None => return Err("catalog header has no catalogVersion".to_owned()),
    }
    Ok(Header {
        generated_ms: object
            .get("generatedMs")
            .and_then(Value::as_i64)
            .unwrap_or(0),
        count: object
            .get("count")
            .and_then(Value::as_u64)
            .and_then(|count| usize::try_from(count).ok())
            .unwrap_or(0),
    })
}

/// One song line before validation.
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub(super) struct Row {
    #[serde(deserialize_with = "text")]
    pub(super) id: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) title: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) artist: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) album_artist: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) album: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) album_key: Option<String>,
    #[serde(deserialize_with = "integer")]
    pub(super) track: Option<i64>,
    #[serde(deserialize_with = "integer")]
    pub(super) disc: Option<i64>,
    #[serde(deserialize_with = "integer")]
    pub(super) year: Option<i64>,
    #[serde(deserialize_with = "text")]
    pub(super) genre: Option<String>,
    #[serde(deserialize_with = "integer")]
    pub(super) duration_ms: Option<i64>,
    #[serde(deserialize_with = "text")]
    pub(super) path: Option<String>,
    #[serde(deserialize_with = "integer")]
    pub(super) size: Option<i64>,
    #[serde(deserialize_with = "text")]
    pub(super) suffix: Option<String>,
    #[serde(deserialize_with = "integer")]
    pub(super) bit_rate: Option<i64>,
    #[serde(deserialize_with = "integer")]
    pub(super) sample_rate: Option<i64>,
    #[serde(deserialize_with = "integer")]
    pub(super) bit_depth: Option<i64>,
    #[serde(deserialize_with = "integer")]
    pub(super) channels: Option<i64>,
    #[serde(deserialize_with = "text")]
    pub(super) isrc: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) match_key: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) cover_path: Option<String>,
    #[serde(deserialize_with = "text")]
    pub(super) web_cover_path: Option<String>,
    #[serde(deserialize_with = "integer")]
    pub(super) added_ms: Option<i64>,
    #[serde(deserialize_with = "decimal")]
    pub(super) track_gain: Option<f64>,
    #[serde(deserialize_with = "decimal")]
    pub(super) album_gain: Option<f64>,
    #[serde(deserialize_with = "decimal")]
    pub(super) track_peak: Option<f64>,
    #[serde(deserialize_with = "decimal")]
    pub(super) album_peak: Option<f64>,
    #[serde(deserialize_with = "flag")]
    pub(super) explicit: Option<bool>,
}

pub(super) fn row(line: &[u8]) -> Option<Row> {
    serde_json::from_slice(line).ok()
}

/// A string (numbers are rendered); anything else is absent. Kept as sent:
/// required fields may legitimately be empty strings.
fn text<'de, D: Deserializer<'de>>(deserializer: D) -> Result<Option<String>, D::Error> {
    struct TextVisitor;
    impl<'de> serde::de::Visitor<'de> for TextVisitor {
        type Value = Option<String>;
        fn expecting(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            formatter.write_str("a string, number, or other JSON value")
        }
        fn visit_str<E: serde::de::Error>(self, v: &str) -> Result<Self::Value, E> {
            Ok(Some(v.to_owned()))
        }
        fn visit_string<E: serde::de::Error>(self, v: String) -> Result<Self::Value, E> {
            Ok(Some(v))
        }
        fn visit_i64<E: serde::de::Error>(self, v: i64) -> Result<Self::Value, E> {
            Ok(Some(v.to_string()))
        }
        fn visit_u64<E: serde::de::Error>(self, v: u64) -> Result<Self::Value, E> {
            Ok(Some(v.to_string()))
        }
        fn visit_f64<E: serde::de::Error>(self, v: f64) -> Result<Self::Value, E> {
            // As JSON prints it ("2.0", "1e21"), which Rust's own Display does not.
            Ok(serde_json::Number::from_f64(v).map(|number| number.to_string()))
        }
        fn visit_bool<E: serde::de::Error>(self, _: bool) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_none<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_unit<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_seq<A: serde::de::SeqAccess<'de>>(
            self,
            mut seq: A,
        ) -> Result<Self::Value, A::Error> {
            while seq.next_element::<serde::de::IgnoredAny>()?.is_some() {}
            Ok(None)
        }
        fn visit_map<A: serde::de::MapAccess<'de>>(
            self,
            mut map: A,
        ) -> Result<Self::Value, A::Error> {
            while map
                .next_entry::<serde::de::IgnoredAny, serde::de::IgnoredAny>()?
                .is_some()
            {}
            Ok(None)
        }
    }
    deserializer.deserialize_any(TextVisitor)
}

/// An integer, from a number (fractions truncate) or a numeric string.
fn integer<'de, D: Deserializer<'de>>(deserializer: D) -> Result<Option<i64>, D::Error> {
    struct IntVisitor;
    impl<'de> serde::de::Visitor<'de> for IntVisitor {
        type Value = Option<i64>;
        fn expecting(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            formatter.write_str("an integer, number, numeric string, or other JSON value")
        }
        fn visit_i64<E: serde::de::Error>(self, v: i64) -> Result<Self::Value, E> {
            Ok(Some(v))
        }
        fn visit_u64<E: serde::de::Error>(self, v: u64) -> Result<Self::Value, E> {
            Ok(i64::try_from(v).ok().or_else(|| {
                let f = v as f64;
                (f.is_finite() && f.abs() < 9.0e15).then_some(f.trunc() as i64)
            }))
        }
        fn visit_f64<E: serde::de::Error>(self, v: f64) -> Result<Self::Value, E> {
            Ok((v.is_finite() && v.abs() < 9.0e15).then_some(v.trunc() as i64))
        }
        fn visit_str<E: serde::de::Error>(self, text: &str) -> Result<Self::Value, E> {
            let text = text.trim();
            Ok(text.parse::<i64>().ok().or_else(|| {
                text.parse::<f64>()
                    .ok()
                    .filter(|value| value.is_finite() && value.abs() < 9.0e15)
                    .map(|value| value.trunc() as i64)
            }))
        }
        fn visit_bool<E: serde::de::Error>(self, _: bool) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_none<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_unit<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_seq<A: serde::de::SeqAccess<'de>>(
            self,
            mut seq: A,
        ) -> Result<Self::Value, A::Error> {
            while seq.next_element::<serde::de::IgnoredAny>()?.is_some() {}
            Ok(None)
        }
        fn visit_map<A: serde::de::MapAccess<'de>>(
            self,
            mut map: A,
        ) -> Result<Self::Value, A::Error> {
            while map
                .next_entry::<serde::de::IgnoredAny, serde::de::IgnoredAny>()?
                .is_some()
            {}
            Ok(None)
        }
    }
    deserializer.deserialize_any(IntVisitor)
}

/// A finite number, from a number or a string such as `-4.2 dB`.
fn decimal<'de, D: Deserializer<'de>>(deserializer: D) -> Result<Option<f64>, D::Error> {
    struct DecimalVisitor;
    impl<'de> serde::de::Visitor<'de> for DecimalVisitor {
        type Value = Option<f64>;
        fn expecting(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            formatter.write_str("a finite number, numeric string, or other JSON value")
        }
        fn visit_i64<E: serde::de::Error>(self, v: i64) -> Result<Self::Value, E> {
            Ok(Some(v as f64))
        }
        fn visit_u64<E: serde::de::Error>(self, v: u64) -> Result<Self::Value, E> {
            Ok(Some(v as f64))
        }
        fn visit_f64<E: serde::de::Error>(self, v: f64) -> Result<Self::Value, E> {
            Ok(v.is_finite().then_some(v))
        }
        fn visit_str<E: serde::de::Error>(self, text: &str) -> Result<Self::Value, E> {
            let text = text.trim();
            let text = text
                .strip_suffix("dB")
                .or_else(|| text.strip_suffix("db"))
                .unwrap_or(text);
            Ok(text.trim().parse::<f64>().ok().filter(|v| v.is_finite()))
        }
        fn visit_bool<E: serde::de::Error>(self, _: bool) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_none<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_unit<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_seq<A: serde::de::SeqAccess<'de>>(
            self,
            mut seq: A,
        ) -> Result<Self::Value, A::Error> {
            while seq.next_element::<serde::de::IgnoredAny>()?.is_some() {}
            Ok(None)
        }
        fn visit_map<A: serde::de::MapAccess<'de>>(
            self,
            mut map: A,
        ) -> Result<Self::Value, A::Error> {
            while map
                .next_entry::<serde::de::IgnoredAny, serde::de::IgnoredAny>()?
                .is_some()
            {}
            Ok(None)
        }
    }
    deserializer.deserialize_any(DecimalVisitor)
}

/// A boolean, also from `0`/`1` and `"true"`/`"explicit"`.
fn flag<'de, D: Deserializer<'de>>(deserializer: D) -> Result<Option<bool>, D::Error> {
    struct FlagVisitor;
    impl<'de> serde::de::Visitor<'de> for FlagVisitor {
        type Value = Option<bool>;
        fn expecting(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            formatter.write_str("a boolean, number, flag string, or other JSON value")
        }
        fn visit_bool<E: serde::de::Error>(self, v: bool) -> Result<Self::Value, E> {
            Ok(Some(v))
        }
        fn visit_i64<E: serde::de::Error>(self, v: i64) -> Result<Self::Value, E> {
            Ok(Some(v != 0))
        }
        fn visit_u64<E: serde::de::Error>(self, v: u64) -> Result<Self::Value, E> {
            Ok(Some(v != 0))
        }
        fn visit_f64<E: serde::de::Error>(self, v: f64) -> Result<Self::Value, E> {
            Ok(Some(v != 0.0))
        }
        fn visit_str<E: serde::de::Error>(self, text: &str) -> Result<Self::Value, E> {
            let trimmed = text.trim();
            Ok(
                if trimmed.eq_ignore_ascii_case("true")
                    || trimmed == "1"
                    || trimmed.eq_ignore_ascii_case("yes")
                    || trimmed.eq_ignore_ascii_case("explicit")
                {
                    Some(true)
                } else if trimmed.eq_ignore_ascii_case("false")
                    || trimmed == "0"
                    || trimmed.eq_ignore_ascii_case("no")
                    || trimmed.eq_ignore_ascii_case("clean")
                    || trimmed.is_empty()
                {
                    Some(false)
                } else {
                    None
                },
            )
        }
        fn visit_none<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_unit<E: serde::de::Error>(self) -> Result<Self::Value, E> {
            Ok(None)
        }
        fn visit_seq<A: serde::de::SeqAccess<'de>>(
            self,
            mut seq: A,
        ) -> Result<Self::Value, A::Error> {
            while seq.next_element::<serde::de::IgnoredAny>()?.is_some() {}
            Ok(None)
        }
        fn visit_map<A: serde::de::MapAccess<'de>>(
            self,
            mut map: A,
        ) -> Result<Self::Value, A::Error> {
            while map
                .next_entry::<serde::de::IgnoredAny, serde::de::IgnoredAny>()?
                .is_some()
            {}
            Ok(None)
        }
    }
    deserializer.deserialize_any(FlagVisitor)
}
