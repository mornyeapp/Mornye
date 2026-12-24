use super::Backend;
use mornye_core::metadata::share::{self, Provider, Request, ShareResult};
use mornye_providers::resolver::{Check, ResolverError};
use serde_json::Value;
use std::collections::{BTreeMap, VecDeque};
use std::time::{Duration, Instant};

// Some catalogs return an empty list even on temporary search failures.
const MISS_TTL: Duration = Duration::from_secs(60);

struct CachedResponse {
    json: String,
    expires_at: Option<Instant>,
}

#[derive(Default)]
pub(super) struct Cache {
    values: BTreeMap<(u64, String), CachedResponse>,
    order: VecDeque<(u64, String)>,
}

impl Cache {
    pub fn clear(&mut self) {
        self.values.clear();
        self.order.clear();
    }

    fn get(&self, key: &(u64, String), now: Instant) -> Option<&str> {
        let value = self.values.get(key)?;
        value
            .expires_at
            .is_none_or(|end| now < end)
            .then_some(value.json.as_str())
    }

    fn put(&mut self, key: (u64, String), json: String, complete: bool) {
        if !self.values.contains_key(&key) {
            self.order.push_back(key.clone());
        }
        let expires_at = (!complete).then(|| Instant::now() + MISS_TTL);
        self.values.insert(key, CachedResponse { json, expires_at });
        while self.order.len() > 128 {
            if let Some(oldest) = self.order.pop_front() {
                self.values.remove(&oldest);
            }
        }
    }
}

impl Backend {
    pub fn find_collection_across_extensions_json(
        &self,
        request_json: &str,
        check: &Check<'_>,
    ) -> Result<String, String> {
        self.metadata_operation(60, check, |check| {
            let request = Request::parse(request_json)
                .map_err(|error| ResolverError::Failed(error.to_string()))?;
            if request.name.is_empty() {
                return Ok("[]".into());
            }
            let revision = self.manager.metadata_revision();
            let providers = self
                .manager
                .share_providers(&request.source_extension_id, &request.kind)
                .map_err(|error| ResolverError::Failed(error.to_string()))?;
            let key = (revision, request.cache_key(&providers));
            if let Some(cached) = self
                .share_cache
                .lock()
                .expect("share cache lock")
                .get(&key, Instant::now())
            {
                return Ok(cached.to_owned());
            }
            let query = request.query();
            // Go searches all providers concurrently; retain snapshot order on join.
            let results = std::thread::scope(|scope| {
                let workers: Vec<_> = providers
                    .iter()
                    .map(|provider| {
                        let request = &request;
                        let query = &query;
                        scope
                            .spawn(move || self.share_for_provider(provider, request, query, check))
                    })
                    .collect();
                workers
                    .into_iter()
                    .map(|worker| {
                        worker
                            .join()
                            .map_err(|_| ResolverError::Failed("collection search panicked".into()))
                    })
                    .collect::<Result<Vec<_>, _>>()
            })?;
            check().map_err(ResolverError::Cancelled)?;
            let response = serde_json::to_string(&results)
                .map_err(|error| ResolverError::Failed(error.to_string()))?;
            if revision == self.manager.metadata_revision()
                && results.iter().all(ShareResult::cacheable)
            {
                self.share_cache.lock().expect("share cache lock").put(
                    key,
                    response.clone(),
                    results.iter().all(|result| result.found),
                );
            }
            Ok(response)
        })
    }

    fn share_for_provider(
        &self,
        provider: &Provider,
        request: &Request,
        query: &str,
        check: &Check<'_>,
    ) -> ShareResult {
        let fetch = || -> Result<ShareResult, ResolverError> {
            if let Some(filter) = &provider.collection_filter {
                let arguments =
                    serde_json::json!([query, {"filter":filter,"limit":10}]).to_string();
                let custom =
                    self.provider_metadata_call(&provider.id, "customSearch", &arguments, check);
                check().map_err(ResolverError::Cancelled)?;
                if let Ok(Value::Array(tracks)) = custom
                    && !tracks.is_empty()
                {
                    let result = share::select(provider, request, &tracks);
                    if result.found || request.kind != "album" {
                        return Ok(result);
                    }
                }
            }
            // A catalog may list only other editions in album search. A song
            // can still point to the requested album through its album ID.
            let arguments = serde_json::json!([query, 10]).to_string();
            let result =
                self.provider_metadata_call(&provider.id, "searchTracks", &arguments, check)?;
            let tracks = result["tracks"]
                .as_array()
                .map(Vec::as_slice)
                .unwrap_or_default();
            Ok(share::select(provider, request, tracks))
        };
        match fetch() {
            Ok(result) => result,
            Err(error) => {
                let mut result = ShareResult::new(provider);
                result.error = error.to_string();
                result
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Backend, Cache, Instant, MISS_TTL};
    use crate::RuntimeLimits;
    use serde_json::{Value, json};

    #[test]
    fn share_uses_each_catalogs_declared_collection_filter() {
        let root = tempfile::tempdir().unwrap();
        let sources = root.path().join("sources");
        let catalogs = [
            (
                "one",
                json!([{"id":"album"}, {"id":"artist"}]),
                "album",
                "artist",
            ),
            (
                "two",
                json!([{"id":"albums"}, {"id":"artists"}]),
                "albums",
                "artists",
            ),
            (
                "three",
                json!([{"id":"releases","icon":"album"}, {"id":"people","label":"Artists"}]),
                "releases",
                "people",
            ),
            ("legacy", json!([]), "albums", "artists"),
        ];
        for (id, filters, album, artist) in &catalogs {
            let source = sources.join(id);
            std::fs::create_dir_all(&source).unwrap();
            std::fs::write(
                source.join("manifest.json"),
                json!({
                    "name":id, "displayName":id, "version":"1", "type":["metadata_provider"],
                    "description":"Example catalog",
                    "searchBehavior":{"enabled":true, "filters":filters},
                    "capabilities":{"shareUrlTemplates":{
                        "album":"https://example.invalid/album/{id}",
                        "artist":"https://example.invalid/artist/{id}"
                    }}
                })
                .to_string(),
            )
            .unwrap();
            std::fs::write(source.join("index.js"), format!(r#"
                registerExtension({{
                    customSearch(query, options) {{
                        if (options.filter === "{album}" && query === 'Example "Collection" Vol. 1 Example Artist')
                            return [{{item_type:"album", id:"001", name:'Example "Collection" Vol. 1', artists:"Example Artist"}}];
                        if (options.filter === "{artist}" && query === "Example Artist")
                            return [{{item_type:"artist", id:"002", name:"Example Artist"}}];
                        if (query === "Other Vol. 1 Example Artist")
                            return [{{item_type:"album", id:"004", name:"Other Vol. 2", artists:"Example Artist"}}];
                        return [];
                    }},
                    searchTracks(query) {{
                        if (query !== "Other Vol. 1 Example Artist") return [];
                        return [{{id:"song", name:"Song", artists:"Example Artist",
                            album_name:"Other Vol. 1", album_id:"003", external_urls:"https://example.invalid/song"}}];
                    }}
                }});
            "#)).unwrap();
        }
        let backend = Backend::new(
            &sources,
            &root.path().join("data"),
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
            "1",
            RuntimeLimits::default(),
        )
        .unwrap();
        backend.load_all().unwrap();
        for (id, ..) in &catalogs {
            backend.set_enabled(id, true).unwrap();
        }
        for (request, suffix) in [
            (
                json!({"type":"album", "name": r#"Example "Collection" Vol. 1"#, "artists":"Example Artist"}),
                "album/001",
            ),
            (
                json!({"type":"artist", "name":"Example Artist"}),
                "artist/002",
            ),
            (
                json!({"type":"album", "name":"Other Vol. 1", "artists":"Example Artist"}),
                "album/003",
            ),
        ] {
            let response = backend
                .find_collection_across_extensions_json(&request.to_string(), &|| Ok(()))
                .unwrap();
            let results: Vec<Value> = serde_json::from_str(&response).unwrap();
            assert_eq!(results.len(), catalogs.len());
            for result in results {
                assert_eq!(
                    result["url"],
                    format!("https://example.invalid/{suffix}"),
                    "{result}"
                );
            }
        }
    }

    #[test]
    fn a_partial_result_can_be_searched_again_without_restarting() {
        let mut cache = Cache::default();
        let key = (0, "album".to_owned());
        cache.put(key.clone(), "partial".into(), false);
        let now = Instant::now();
        assert_eq!(cache.get(&key, now), Some("partial"));
        assert_eq!(cache.get(&key, now + MISS_TTL), None);
        cache.put(key.clone(), "complete".into(), true);
        assert_eq!(cache.get(&key, now + MISS_TTL), Some("complete"));
        assert_eq!(cache.order.len(), 1);
    }

    #[test]
    fn collection_share_cache_is_bounded_fifo_and_revisions_are_distinct() {
        let mut cache = Cache::default();
        for index in 0..128 {
            cache.put((0, index.to_string()), "original".into(), true);
        }
        assert!(cache.values.contains_key(&(0, "0".into())));
        cache.put((0, "0".into()), "updated".into(), true);
        cache.put((1, "0".into()), "new revision".into(), true);
        assert_eq!(cache.values.len(), 128);
        assert!(!cache.values.contains_key(&(0, "0".into())));
        assert!(cache.values.contains_key(&(0, "1".into())));
        assert_eq!(
            cache.get(&(1, "0".into()), Instant::now()),
            Some("new revision")
        );
        cache.clear();
        assert!(cache.values.is_empty() && cache.order.is_empty());
    }
}
