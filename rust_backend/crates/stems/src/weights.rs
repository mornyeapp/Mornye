//! Reads a model file: a JSON index, then the numbers in half precision.

use crate::math::widen;
use std::collections::HashMap;
use std::ops::Range;
use std::path::Path;

#[derive(Debug, thiserror::Error)]
pub enum ModelError {
    #[error("the model could not be read: {0}")]
    Read(#[from] std::io::Error),
    #[error("this is not the expected model: {0}")]
    Wrong(String),
    #[error("this processor cannot run the model")]
    Processor,
}

struct Entry {
    shape: Vec<usize>,
    bytes: Range<usize>,
}

/// The numbers stay in half precision, half the memory, until a step of the
/// network needs them.
pub struct Weights {
    data: Vec<u8>,
    entries: HashMap<String, Entry>,
}

fn wrong(what: impl Into<String>) -> ModelError {
    ModelError::Wrong(what.into())
}

impl Weights {
    /// Far above the known model, so a wrong file is not read into memory.
    const MOST: u64 = 256 * 1024 * 1024;

    pub fn open(path: &Path) -> Result<Self, ModelError> {
        if std::fs::metadata(path)?.len() > Self::MOST {
            return Err(wrong("too large"));
        }
        Self::parse(std::fs::read(path)?)
    }

    pub fn parse(data: Vec<u8>) -> Result<Self, ModelError> {
        let size = data.first_chunk::<8>().ok_or_else(|| wrong("no index"))?;
        let start = usize::try_from(u64::from_le_bytes(*size))
            .ok()
            .and_then(|size| size.checked_add(8))
            .filter(|start| *start <= data.len())
            .ok_or_else(|| wrong("the index is cut off"))?;
        let index: serde_json::Map<String, serde_json::Value> =
            serde_json::from_slice(&data[8..start]).map_err(|error| wrong(error.to_string()))?;
        let mut entries = HashMap::new();
        for (name, value) in index {
            if name == "__metadata__" {
                continue;
            }
            let numbers = |key: &str| -> Option<Vec<usize>> {
                let list = value.get(key)?.as_array()?;
                list.iter()
                    .map(|v| usize::try_from(v.as_u64()?).ok())
                    .collect()
            };
            let entry = (|| {
                let shape = numbers("shape")?;
                let [from, to] = numbers("data_offsets")?.try_into().ok()?;
                let bytes = start.checked_add(from)?..start.checked_add(to)?;
                let count = shape.iter().try_fold(2usize, |a, b| a.checked_mul(*b))?;
                let fits =
                    bytes.end <= data.len() && bytes.start.checked_add(count) == Some(bytes.end);
                (value.get("dtype")?.as_str()? == "F16" && fits).then_some(Entry { shape, bytes })
            })();
            entries.insert(name.clone(), entry.ok_or_else(|| wrong(name))?);
        }
        Ok(Self { data, entries })
    }

    /// Checks a shape once, so [Self::get] can rely on it.
    pub fn expect(&self, name: &str, shape: &[usize]) -> Result<(), ModelError> {
        match self.entries.get(name) {
            Some(entry) if entry.shape == shape => Ok(()),
            _ => Err(wrong(name)),
        }
    }

    pub fn get(&self, name: &str) -> Vec<f32> {
        let entry = &self.entries[name];
        self.data[entry.bytes.clone()]
            .as_chunks::<2>()
            .0
            .iter()
            .map(|half| widen(u16::from_le_bytes(*half)))
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn file(index: &str, data: &[u8]) -> Vec<u8> {
        let mut file = (index.len() as u64).to_le_bytes().to_vec();
        file.extend_from_slice(index.as_bytes());
        file.extend_from_slice(data);
        file
    }

    #[test]
    fn reads_a_model_and_turns_other_files_away() {
        let index =
            r#"{"__metadata__":{"a":"b"},"x":{"dtype":"F16","shape":[1,2],"data_offsets":[0,4]}}"#;
        let good = Weights::parse(file(index, &[0, 0x3c, 0, 0xc0])).unwrap();
        assert_eq!(good.get("x"), [1.0, -2.0]);
        assert!(good.expect("x", &[1, 2]).is_ok());
        assert!(good.expect("x", &[2, 1]).is_err());
        assert!(good.expect("y", &[1, 2]).is_err());

        for bad in [
            Vec::new(),
            vec![255; 20],
            file("{}", &[])[..9].to_vec(),
            file(index, &[0, 0x3c]),
            file(&index.replace("F16", "F32"), &[0; 8]),
            file(&index.replace("[1,2]", "[1,3]"), &[0; 8]),
            file(&index.replace("[0,4]", "[4,0]"), &[0; 8]),
            file("<html>", b"not found"),
        ] {
            assert!(Weights::parse(bad).is_err());
        }
    }
}
