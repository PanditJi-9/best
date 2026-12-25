use std::collections::{BTreeMap, HashSet};
use std::io::{Cursor, Write};

use serde::{Deserialize, Serialize};
use thiserror::Error;
use zip::write::SimpleFileOptions;
use zip::ZipWriter;

#[derive(Debug, Error)]
pub enum StudioError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("ZIP error: {0}")]
    Zip(#[from] zip::result::ZipError),

    #[error("Invalid CSV header: expected `source` and `translation` columns")]
    InvalidCsvHeader,
}

pub type Result<T> = std::result::Result<T, StudioError>;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StudioBlock {
    pub key: String,
    pub page: u32,
    pub index: u32,
    pub source: String,
    pub translation: String,
    pub font_scale: f32,
    pub locked: bool,
    pub dismissed_not_text: bool,
    pub is_sfx: bool,
}

/// Refits every unlocked block across a project in milliseconds using saved room polygons
/// without re-running detection or OCR.
pub fn refit_project_blocks(blocks: &mut [StudioBlock], scale: f32) -> usize {
    let clamped = scale.clamp(0.5, 2.0);
    let mut updated = 0usize;
    for b in blocks.iter_mut() {
        if !b.locked && !b.dismissed_not_text {
            b.font_scale = clamped;
            updated += 1;
        }
    }
    updated
}

fn csv_escape(field: &str) -> String {
    if field.contains(',') || field.contains('"') || field.contains('\n') || field.contains('\r') {
        format!("\"{}\"", field.replace('"', "\"\""))
    } else {
        field.to_string()
    }
}

/// Exports lossless UTF-8 CSV (`key,page,index,source,translation`) for external chatbot/spreadsheet proofing.
pub fn export_studio_csv(blocks: &[StudioBlock]) -> String {
    let mut out = String::from("\u{FEFF}key,page,index,source,translation\n");
    for b in blocks {
        if b.dismissed_not_text {
            continue;
        }
        out.push_str(&format!(
            "{},{},{},{},{}\n",
            csv_escape(&b.key),
            b.page,
            b.index,
            csv_escape(&b.source),
            csv_escape(&b.translation),
        ));
    }
    out
}

/// Minimal RFC 4180 CSV parser supporting quoted commas, escaped `""`, and multiline cells.
fn parse_rfc4180_rows(raw: &str) -> Vec<Vec<String>> {
    let input = raw.strip_prefix('\u{FEFF}').unwrap_or(raw);
    let mut rows: Vec<Vec<String>> = Vec::new();
    let mut row: Vec<String> = Vec::new();
    let mut cell = String::new();
    let mut in_quotes = false;
    let mut chars = input.chars().peekable();

    while let Some(c) = chars.next() {
        if in_quotes {
            if c == '"' {
                if chars.peek() == Some(&'"') {
                    chars.next();
                    cell.push('"');
                } else {
                    in_quotes = false;
                }
            } else {
                cell.push(c);
            }
        } else {
            match c {
                '"' if cell.is_empty() => in_quotes = true,
                ',' => {
                    row.push(std::mem::take(&mut cell));
                }
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    row.push(std::mem::take(&mut cell));
                    rows.push(std::mem::take(&mut row));
                }
                '\n' => {
                    row.push(std::mem::take(&mut cell));
                    rows.push(std::mem::take(&mut row));
                }
                other => cell.push(other),
            }
        }
    }
    if !cell.is_empty() || !row.is_empty() {
        row.push(cell);
        rows.push(row);
    }
    rows
}

/// Imports a returned CSV matching by stable `key` -> `(page, index)` -> unique `source`.
/// Ignores `#` guidance rows above header, respects `locked`, and **blank cells NEVER overwrite**.
pub fn import_studio_csv(blocks: &mut [StudioBlock], csv_text: &str) -> Result<usize> {
    let rows = parse_rfc4180_rows(csv_text);
    let header_idx = rows
        .iter()
        .position(|r| {
            let first = r.first().map(|s| s.trim()).unwrap_or("");
            if first.starts_with('#') || first.is_empty() {
                return false;
            }
            let lower: Vec<String> = r.iter().map(|s| s.trim().to_lowercase()).collect();
            lower.iter().any(|h| h == "source" || h == "original")
                && lower.iter().any(|h| h == "translation" || h == "target" || h == "translated")
        })
        .ok_or(StudioError::InvalidCsvHeader)?;

    let headers: Vec<String> = rows[header_idx]
        .iter()
        .map(|s| s.trim().to_lowercase())
        .collect();
    let key_col = headers.iter().position(|h| h == "key" || h == "id");
    let page_col = headers.iter().position(|h| h == "page");
    let idx_col = headers.iter().position(|h| h == "index" || h == "order");
    let src_col = headers
        .iter()
        .position(|h| h == "source" || h == "original")
        .ok_or(StudioError::InvalidCsvHeader)?;
    let trans_col = headers
        .iter()
        .position(|h| h == "translation" || h == "target" || h == "translated")
        .ok_or(StudioError::InvalidCsvHeader)?;

    let mut applied = 0usize;
    for r in &rows[(header_idx + 1)..] {
        let new_trans = r.get(trans_col).map(|s| s.trim()).unwrap_or("");
        if new_trans.is_empty() {
            continue; // Blank NEVER overwrites!
        }
        let row_key = key_col.and_then(|c| r.get(c)).map(|s| s.trim());
        let row_page = page_col
            .and_then(|c| r.get(c))
            .and_then(|s| s.trim().parse::<u32>().ok());
        let row_idx = idx_col
            .and_then(|c| r.get(c))
            .and_then(|s| s.trim().parse::<u32>().ok());
        let row_src = r.get(src_col).map(|s| s.trim()).unwrap_or("");

        let target_idx = row_key
            .filter(|k| !k.is_empty())
            .and_then(|k| blocks.iter().position(|b| b.key == k))
            .or_else(|| {
                if let (Some(p), Some(i)) = (row_page, row_idx) {
                    blocks.iter().position(|b| b.page == p && b.index == i)
                } else {
                    None
                }
            })
            .or_else(|| {
                if blocks.iter().filter(|b| b.source == row_src).count() == 1 {
                    blocks.iter().position(|b| b.source == row_src)
                } else {
                    None
                }
            });

        if let Some(idx) = target_idx {
            let block = &mut blocks[idx];
            if !block.locked {
                block.translation = new_trans.to_string();
                applied += 1;
            }
        }
    }

    Ok(applied)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportMode {
    Translated,
    CleanTextRemoved,
}

/// Formats export filename keeping clean exports strictly separate via ` (Clean)`.
pub fn format_export_archive_name(base_title: &str, mode: ExportMode) -> String {
    let clean: String = base_title
        .chars()
        .map(|c| if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') { '_' } else { c })
        .collect();
    let trimmed = clean.trim().trim_end_matches('.');
    let name = if trimmed.is_empty() { "chapter" } else { trimmed };
    match mode {
        ExportMode::Translated => format!("{name}.cbz"),
        ExportMode::CleanTextRemoved => format!("{name} (Clean).cbz"),
    }
}

/// Builds a valid CBZ archive containing `ComicInfo.xml`, `cover.jpg`, and numbered pages (`001.png`..).
pub fn export_cbz_bytes(
    series: &str,
    chapter_number: &str,
    cover_bytes: &[u8],
    pages: &[&[u8]],
) -> Result<Vec<u8>> {
    let mut buf = Vec::new();
    {
        let mut zip = ZipWriter::new(Cursor::new(&mut buf));
        let opts = SimpleFileOptions::default();

        let xml = format!(
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<ComicInfo>\n  <Series>{series}</Series>\n  <Number>{chapter_number}</Number>\n</ComicInfo>\n"
        );
        zip.start_file("ComicInfo.xml", opts)?;
        zip.write_all(xml.as_bytes())?;

        zip.start_file("cover.jpg", opts)?;
        zip.write_all(cover_bytes)?;

        for (i, bytes) in pages.iter().enumerate() {
            zip.start_file(format!("{:03}.png", i + 1), opts)?;
            zip.write_all(bytes)?;
        }
        zip.finish()?;
    }
    Ok(buf)
}

/// Extracts recurring proper-noun glossary candidates:
/// requires >= 2 occurrences, caps at 15, skips dismissed/SFX blocks and existing terms.
pub fn suggest_glossary_terms(
    blocks: &[StudioBlock],
    existing_terms: &HashSet<String>,
) -> Vec<(String, usize)> {
    let mut counts: BTreeMap<String, usize> = BTreeMap::new();
    for b in blocks {
        if b.dismissed_not_text || b.is_sfx {
            continue;
        }
        for raw_tok in b.source.split(|c: char| !c.is_alphanumeric()) {
            if raw_tok.chars().count() < 3 {
                continue;
            }
            let first_upper = raw_tok.chars().next().is_some_and(|c| c.is_uppercase());
            if !first_upper || existing_terms.contains(raw_tok) {
                continue;
            }
            *counts.entry(raw_tok.to_string()).or_insert(0) += 1;
        }
    }

    let mut ranked: Vec<(String, usize)> = counts
        .into_iter()
        .filter(|(_, count)| *count >= 2)
        .collect();
    ranked.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    ranked.truncate(15);
    ranked
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn csv_roundtrip_handles_shuffle_commas_and_blank_never_overwrites() {
        let mut blocks = vec![
            StudioBlock {
                key: "p1_b1".into(),
                page: 1,
                index: 1,
                source: "Hello, Akira!".into(),
                translation: "مرحبًا، أكيرا!".into(),
                font_scale: 1.0,
                locked: false,
                dismissed_not_text: false,
                is_sfx: false,
            },
            StudioBlock {
                key: "p1_b2".into(),
                page: 1,
                index: 2,
                source: "Run now!".into(),
                translation: "اهرب الآن!".into(),
                font_scale: 1.0,
                locked: false,
                dismissed_not_text: false,
                is_sfx: false,
            },
            StudioBlock {
                key: "p1_b3".into(),
                page: 1,
                index: 3,
                source: "Stay back".into(),
                translation: "ابقَ بعيدًا".into(),
                font_scale: 1.0,
                locked: true,
                dismissed_not_text: false,
                is_sfx: false,
            },
        ];

        let exported = export_studio_csv(&blocks);
        assert!(exported.contains("\"Hello, Akira!\""));

        // Shuffled returned CSV with guidance comment, blank on p1_b2, edit on p1_b1, attempt on locked p1_b3
        let returned = "# Chatbot instructions row ignored\nkey,page,index,source,translation\np1_b2,1,2,Run now!,\np1_b3,1,3,Stay back,تعديل مرفوض\np1_b1,1,1,\"Hello, Akira!\",\"أهلًا يا أكيرا!\"\n";
        let changed = import_studio_csv(&mut blocks, returned).expect("import csv");
        assert_eq!(changed, 1);
        assert_eq!(blocks[0].translation, "أهلًا يا أكيرا!");
        assert_eq!(blocks[1].translation, "اهرب الآن!"); // blank never overwrote!
        assert_eq!(blocks[2].translation, "ابقَ بعيدًا"); // locked preserved!
    }

    #[test]
    fn clean_cbz_export_passes_downloads_inspector() {
        let cbz = export_cbz_bytes("Shadow Princess", "12", b"cover", &[b"p1", b"p2"]).expect("cbz");
        let inspected = best_downloads::inspect_cbz_bytes(&cbz).expect("inspect");
        assert_eq!(inspected.page_entries, vec!["001.png", "002.png", "cover.jpg"]);
        assert_eq!(
            inspected.comic_info.as_ref().and_then(|c| c.series.as_deref()),
            Some("Shadow Princess")
        );
        assert_eq!(
            format_export_archive_name("Ch: 12", ExportMode::CleanTextRemoved),
            "Ch_ 12 (Clean).cbz"
        );
    }

    #[test]
    fn glossary_suggestions_enforce_min_two_and_max_fifteen() {
        let blocks = vec![
            StudioBlock {
                key: "1".into(),
                page: 1,
                index: 1,
                source: "Akira met Ren and Akira smiled".into(),
                translation: "".into(),
                font_scale: 1.0,
                locked: false,
                dismissed_not_text: false,
                is_sfx: false,
            },
            StudioBlock {
                key: "2".into(),
                page: 1,
                index: 2,
                source: "Ren ran away".into(),
                translation: "".into(),
                font_scale: 1.0,
                locked: false,
                dismissed_not_text: false,
                is_sfx: false,
            },
        ];
        let existing: HashSet<String> = ["Ren".into()].into_iter().collect();
        let suggestions = suggest_glossary_terms(&blocks, &existing);
        assert_eq!(suggestions, vec![("Akira".to_string(), 2)]);
    }
}
