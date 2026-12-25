pub mod arabic;
pub mod memory;

pub use arabic::{explain_http_status, polish_arabic_dialogue, replace_whole_phrase};
pub use memory::{
    classify_retry, compute_series_memory_hash, edit_similarity, format_zero_padded_keys,
    recall_fuzzy_correction, remap_retired_model_id, ArabicRegister, GenderTag, GlossaryEntry,
    RetryAction, MAX_CORRECTIONS_PER_SCOPE, MAX_LLM_REPLY_BYTES, MAX_SERIES_NOTES_CHARS,
};

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn arabic_polisher_uses_unicode_boundaries_and_rule_ordering() {
        assert_eq!(polish_arabic_dialogue("أنت يمين؟"), "أنت محق؟");
        assert_eq!(polish_arabic_dialogue("يمين؟"), "أليس كذلك؟");
        assert_eq!(polish_arabic_dialogue("هذا قطعة من الكعكة!"), "هذا أمر سهل للغاية!");
        assert_eq!(polish_arabic_dialogue("ماذا؟ ..."), "ماذا؟ …");
        assert!(explain_http_status(401, true).contains("API"));
        assert!(explain_http_status(429, false).contains("quota"));
    }

    #[test]
    fn series_memory_hash_invalidates_on_any_glossary_or_register_edit() {
        let g1 = vec![GlossaryEntry {
            source_term: "Akira".into(),
            target_term: "أكيرا".into(),
            gender_tag: Some(GenderTag::Masc),
            pronoun_hint: Some("هو".into()),
        }];
        let h1 = compute_series_memory_hash(&g1, ArabicRegister::LightFusha, "note", "v1");

        let g2 = vec![GlossaryEntry {
            source_term: "Akira".into(),
            target_term: "أكيرا".into(),
            gender_tag: Some(GenderTag::Fem),
            pronoun_hint: Some("هي".into()),
        }];
        let h2 = compute_series_memory_hash(&g2, ArabicRegister::LightFusha, "note", "v1");
        assert_ne!(h1, h2, "gender tag edit must invalidate cache hash");

        let h3 = compute_series_memory_hash(&g1, ArabicRegister::FormalFusha, "note", "v1");
        assert_ne!(h1, h3, "register edit must invalidate cache hash");
    }

    #[test]
    fn retry_taxonomy_and_retired_model_remapping() {
        assert_eq!(remap_retired_model_id("deepseek-chat"), "deepseek-v4-flash");
        assert_eq!(remap_retired_model_id("gemini-2.0-flash"), "gemini-3.6-flash");
        assert_eq!(
            classify_retry(Some(401), 0, false, false, false),
            RetryAction::FailFastAuthOrMissingModel
        );
        assert_eq!(
            classify_retry(Some(429), 2, false, false, false),
            RetryAction::RetryWithBackoff { delay_secs: 4 }
        );
        assert_eq!(
            classify_retry(None, 0, false, true, false),
            RetryAction::RetryWithoutHistory
        );
        assert_eq!(
            classify_retry(None, 0, false, false, true),
            RetryAction::RetryDropOlderHistory
        );
        assert_eq!(
            classify_retry(None, 0, true, false, false),
            RetryAction::RetryHigherTemp {
                temperature_tenths: 4
            }
        );
    }

    #[test]
    fn fuzzy_correction_recall_and_zero_padded_keys() {
        let memory = vec![(
            "لا تقلق، سأعود غداً بالتأكيد".to_string(),
            "لا تقلق، سأعود غدًا حتمًا".to_string(),
        )];
        let hit = recall_fuzzy_correction("لا تقلق، سأعود غدا بالتأكيد", &memory);
        assert_eq!(hit, Some("لا تقلق، سأعود غدًا حتمًا"));

        let keys = format_zero_padded_keys(&["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]);
        assert!(keys.contains_key("001"));
        assert!(keys.contains_key("010"));
    }
}
