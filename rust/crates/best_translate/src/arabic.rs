//! Arabic post-processing using explicit Unicode word boundaries.
//! NEVER uses ASCII `\b`, which silently fails on Arabic letters.

fn is_boundary_char(c: char) -> bool {
    c.is_whitespace()
        || matches!(
            c,
            '.' | ',' | '!' | '?' | '؟' | '،' | ';' | ':' | '…' | '"' | '\'' | '«' | '»' | '(' | ')' | '[' | ']' | '\r' | '\n'
        )
}

/// Replaces whole Arabic/Unicode phrases strictly at Unicode word boundaries.
pub fn replace_whole_phrase(text: &str, needle: &str, replacement: &str) -> String {
    if needle.is_empty() || text.is_empty() {
        return text.to_string();
    }
    let mut out = String::with_capacity(text.len());
    let mut rest = text;

    while let Some(pos) = rest.find(needle) {
        let before_ok = rest[..pos]
            .chars()
            .next_back()
            .map(is_boundary_char)
            .unwrap_or(true);
        let after_idx = pos + needle.len();
        let after_ok = rest[after_idx..]
            .chars()
            .next()
            .map(is_boundary_char)
            .unwrap_or(true);

        if before_ok && after_ok {
            out.push_str(&rest[..pos]);
            out.push_str(replacement);
            rest = &rest[after_idx..];
        } else {
            let split = pos + rest[pos..].chars().next().map(char::len_utf8).unwrap_or(1);
            out.push_str(&rest[..split]);
            rest = &rest[split..];
        }
    }
    out.push_str(rest);
    out
}

/// Arabic polishing rules applied deterministically after machine/LLM translation:
/// - Pronoun-specific fixes BEFORE catch-all literal MT fixes (e.g., "أنت يمين؟" -> "أنت محق؟").
/// - Common comic idioms naturalized.
/// - Zero ASCII `\b` regexes.
pub fn polish_arabic_dialogue(input: &str) -> String {
    let mut s = input.trim().to_string();

    // Ordered rules: pronoun-specific BEFORE catch-all!
    const RULES: &[(&str, &str)] = &[
        ("أنت يمين؟", "أنت محق؟"),
        ("انت يمين؟", "أنت محق؟"),
        ("يمين؟", "أليس كذلك؟"),
        ("كسر ساقًا", "بالتوفيق"),
        ("قطعة من الكعكة", "أمر سهل للغاية"),
    ];

    for (from, to) in RULES {
        s = replace_whole_phrase(&s, from, to);
    }

    // Normalize repeated ASCII punctuation to Arabic/typographic forms
    s = s.replace("...", "…").replace('?', "؟");
    s
}

/// Localized HTTP status explanation in Arabic and English (never leaks API keys).
pub fn explain_http_status(code: u16, arabic: bool) -> &'static str {
    if arabic {
        match code {
            400 => "طلب غير صالح — تحقّق من صيغة الطلب أو إعدادات المزوّد.",
            401 => "مفتاح API غير صحيح أو منتهي الصلاحية.",
            403 => "الوصول مرفوض — قد تكون جلسة الحماية منتهية أو الصلاحية غير كافية.",
            404 => "النموذج غير موجود — ربما حُذف أو تغيّر معرّفه.",
            408 => "انتهت مهلة الاتصال — أعد المحاولة.",
            429 => "تم بلوغ حدّ الاستخدام أو نفد الرصيد مؤقتًا.",
            500 | 502 | 503 | 504 => "الخدمة غير متاحة حاليًا — حاول لاحقًا.",
            _ => "خطأ في الشبكة.",
        }
    } else {
        match code {
            400 => "Bad request — check request format or provider settings.",
            401 => "Unauthorized — invalid or expired API key.",
            403 => "Forbidden — session expired or insufficient permissions.",
            404 => "Model not found — it may have been removed or renamed.",
            408 => "Request timed out — please retry.",
            429 => "Rate limit or quota reached — try again later.",
            500 | 502 | 503 | 504 => "Service temporarily unavailable — retry later.",
            _ => "Network error.",
        }
    }
}
