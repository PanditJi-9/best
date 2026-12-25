pub mod error;
pub mod pacer;
pub mod security;

pub use error::{Result, SourceError};
pub use pacer::{
    diff_stable_chapter_catalog, jittered_delay_ms, normalize_search_query, CatalogChapter,
    CatalogUpdateDiff, MAX_JITTER_MS, MIN_JITTER_MS,
};
pub use security::{
    check_outbound_url, is_lan_or_loopback_host, verify_connector_signature, ConnectorManifest,
    SANDBOX_MAX_MEMORY_BYTES,
};

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};
    use std::collections::HashSet;

    #[test]
    fn blocks_undeclared_domains_and_public_cleartext_http() {
        let allow = vec!["api.example.com".to_string()];
        assert!(check_outbound_url("https://api.example.com/v1/series", &allow).is_ok());
        assert!(check_outbound_url("https://sub.api.example.com/feed", &allow).is_ok());

        let err = check_outbound_url("https://evil.attacker.net/steal", &allow)
            .expect_err("undeclared domain must be blocked");
        assert!(matches!(err, SourceError::DomainNotAllowed { .. }));

        let http_err = check_outbound_url("http://api.example.com/feed", &allow)
            .expect_err("public HTTP must be blocked");
        assert!(matches!(http_err, SourceError::CleartextBlocked(_)));

        // LAN self-hosted Komga/Kavita allowed with explicit allowlist
        assert!(check_outbound_url("http://192.168.1.50:25600/opds", &["192.168.1.50".to_string()]).is_ok());
    }

    #[test]
    fn ed25519_signature_verification_rejects_tampering_and_oversized_memory() {
        let seed = [7u8; 32];
        let signing = SigningKey::from_bytes(&seed);
        let pub_bytes = signing.verifying_key().to_bytes();

        let manifest = ConnectorManifest {
            id: "opds-demo".into(),
            name: "OPDS Demo".into(),
            version: "1.0.0".into(),
            allowed_domains: vec!["catalog.example.org".into()],
            memory_limit_bytes: 8 * 1024 * 1024,
            update_mode: "chapter_id".into(),
        };
        let canonical = serde_json::to_vec(&manifest).expect("json");
        let sig = signing.sign(&canonical).to_bytes();

        let fp = verify_connector_signature(&manifest, &pub_bytes, &sig).expect("valid sig");
        assert_eq!(fp.len(), 64);

        let mut tampered = manifest.clone();
        tampered.allowed_domains.push("evil.org".into());
        assert!(matches!(
            verify_connector_signature(&tampered, &pub_bytes, &sig),
            Err(SourceError::InvalidSignature)
        ));

        let mut oversized = manifest;
        oversized.memory_limit_bytes = SANDBOX_MAX_MEMORY_BYTES + 1;
        assert!(matches!(
            verify_connector_signature(&oversized, &pub_bytes, &sig),
            Err(SourceError::SandboxMemoryExceeded { .. })
        ));
    }

    #[test]
    fn stable_chapter_diff_rejects_incomplete_or_duplicate_catalogs() {
        let known: HashSet<String> = ["ch_1".into(), "ch_2".into()].into_iter().collect();

        assert!(matches!(
            diff_stable_chapter_catalog(&known, &[], true),
            Err(SourceError::IncompleteCatalog)
        ));
        assert!(matches!(
            diff_stable_chapter_catalog(
                &known,
                &[CatalogChapter {
                    stable_chapter_id: "ch_1".into(),
                    title: "One".into(),
                    number_raw: Some("1".into()),
                }],
                false,
            ),
            Err(SourceError::IncompleteCatalog)
        ));

        // Duplicate IDs rejected
        let dup = vec![
            CatalogChapter {
                stable_chapter_id: "ch_1".into(),
                title: "A".into(),
                number_raw: None,
            },
            CatalogChapter {
                stable_chapter_id: "ch_1".into(),
                title: "B".into(),
                number_raw: None,
            },
        ];
        assert!(matches!(
            diff_stable_chapter_catalog(&known, &dup, true),
            Err(SourceError::IncompleteCatalog)
        ));

        // Valid diff emits ONLY unseen stable IDs even if titles changed
        let valid = vec![
            CatalogChapter {
                stable_chapter_id: "ch_1".into(),
                title: "Renamed One".into(),
                number_raw: Some("1".into()),
            },
            CatalogChapter {
                stable_chapter_id: "ch_3".into(),
                title: "Chapter Three".into(),
                number_raw: Some("3".into()),
            },
        ];
        let diff = diff_stable_chapter_catalog(&known, &valid, true).expect("valid diff");
        assert_eq!(diff.new_chapters.len(), 1);
        assert_eq!(diff.new_chapters[0].stable_chapter_id, "ch_3");
    }

    #[test]
    fn jitter_bounds_and_arabic_search_normalization() {
        for seed in 0..200u64 {
            let d = jittered_delay_ms(seed, MIN_JITTER_MS, MAX_JITTER_MS);
            assert!((MIN_JITTER_MS..=MAX_JITTER_MS).contains(&d));
        }

        assert_eq!(
            normalize_search_query("أَمِيرَةُ الظِّلالِ"),
            normalize_search_query("اميره الظلال")
        );
    }
}
