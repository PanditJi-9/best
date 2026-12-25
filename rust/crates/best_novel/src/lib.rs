//! Phase 11b — Multi-Volume Local EPUB Light Novel Engine.
//!
//! - Parses EPUB 2/3 archives in pure Rust (`META-INF/container.xml` -> OPF metadata + spine ->
//!   plain XHTML chapter text), reusing `best_downloads::validate_safe_archive_path` against
//!   zip-slip traversal.
//! - Orders multi-volume folders naturally across Latin digits, Arabic-Indic digits (`٠-٩`),
//!   and Japanese part markers (`上 < 中 < 下`, `前編 < 後編`).

use std::cmp::Ordering;
use std::collections::HashMap;
use std::io::{Cursor, Read};

use best_downloads::{natural_cmp, validate_safe_archive_path};
use serde::{Deserialize, Serialize};
use thiserror::Error;
use zip::ZipArchive;

/// Errors raised while inspecting or reading local EPUB files.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum NovelError {
    #[error("unsafe EPUB archive entry path: {0}")]
    UnsafePath(String),
    #[error("missing required EPUB entry: {0}")]
    MissingEntry(String),
    #[error("invalid EPUB archive: {0}")]
    InvalidArchive(String),
}

/// Parsed chapter content extracted from an EPUB spine item.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NovelChapter {
    pub id: String,
    pub href: String,
    pub title: String,
    pub paragraphs: Vec<String>,
}

/// Parsed EPUB volume metadata and ordered chapters.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ParsedEpubVolume {
    pub title: String,
    pub author: Option<String>,
    pub language: String,
    pub is_rtl: bool,
    pub chapters: Vec<NovelChapter>,
}

/// Parses an EPUB ZIP byte slice into structured metadata and clean readable chapters.
pub fn parse_epub_bytes(bytes: &[u8]) -> Result<ParsedEpubVolume, NovelError> {
    let mut zip =
        ZipArchive::new(Cursor::new(bytes)).map_err(|e| NovelError::InvalidArchive(e.to_string()))?;

    // Validate every archive entry path against zip-slip first.
    for i in 0..zip.len() {
        let entry = zip
            .by_index(i)
            .map_err(|e| NovelError::InvalidArchive(e.to_string()))?;
        let name = entry.name().to_string();
        if validate_safe_archive_path(&name).is_err() {
            return Err(NovelError::UnsafePath(name));
        }
    }

    let container_xml = read_zip_string(&mut zip, "META-INF/container.xml")?;
    let opf_path = extract_attr(&container_xml, "full-path")
        .ok_or_else(|| NovelError::MissingEntry("rootfile full-path".into()))?;
    if validate_safe_archive_path(&opf_path).is_err() {
        return Err(NovelError::UnsafePath(opf_path));
    }

    let opf_dir = match opf_path.rfind('/') {
        Some(idx) => &opf_path[..=idx],
        None => "",
    };
    let opf_xml = read_zip_string(&mut zip, &opf_path)?;

    let title = extract_tag_text(&opf_xml, "dc:title")
        .or_else(|| extract_tag_text(&opf_xml, "title"))
        .unwrap_or_else(|| "Untitled Novel".to_string());
    let author = extract_tag_text(&opf_xml, "dc:creator");
    let language = extract_tag_text(&opf_xml, "dc:language").unwrap_or_else(|| "en".to_string());
    let lang_lower = language.to_ascii_lowercase();
    let is_rtl = lang_lower.starts_with("ar")
        || lang_lower.starts_with("he")
        || lang_lower.starts_with("fa")
        || lang_lower.starts_with("ur");

    let manifest = parse_opf_manifest(&opf_xml);
    let spine_ids = parse_opf_spine(&opf_xml);

    let mut chapters = Vec::new();
    for (idx, idref) in spine_ids.into_iter().enumerate() {
        let Some(rel_href) = manifest.get(&idref) else {
            continue;
        };
        let full_href = format!("{opf_dir}{rel_href}");
        if validate_safe_archive_path(&full_href).is_err() {
            return Err(NovelError::UnsafePath(full_href));
        }
        let Ok(xhtml) = read_zip_string(&mut zip, &full_href) else {
            continue;
        };
        let chapter_title = extract_tag_text(&xhtml, "h1")
            .or_else(|| extract_tag_text(&xhtml, "title"))
            .unwrap_or_else(|| format!("Chapter {}", idx + 1));
        let paragraphs = extract_xhtml_paragraphs(&xhtml);
        chapters.push(NovelChapter {
            id: idref,
            href: full_href,
            title: chapter_title,
            paragraphs,
        });
    }

    Ok(ParsedEpubVolume {
        title,
        author,
        language,
        is_rtl,
        chapters,
    })
}

fn read_zip_string(zip: &mut ZipArchive<Cursor<&[u8]>>, path: &str) -> Result<String, NovelError> {
    let mut entry = zip
        .by_name(path)
        .map_err(|_| NovelError::MissingEntry(path.to_string()))?;
    let mut out = String::new();
    entry
        .read_to_string(&mut out)
        .map_err(|e| NovelError::InvalidArchive(e.to_string()))?;
    Ok(out)
}

fn extract_attr(xml: &str, attr_name: &str) -> Option<String> {
    let needle = format!("{attr_name}=\"");
    let start = xml.find(&needle)? + needle.len();
    let end = xml[start..].find('"')?;
    Some(xml[start..start + end].trim().to_string())
}

fn extract_tag_text(xml: &str, tag: &str) -> Option<String> {
    let open = format!("<{tag}");
    let open_idx = xml.find(&open)?;
    let after_open = xml[open_idx..].find('>')? + open_idx + 1;
    let close = format!("</{tag}>");
    let close_idx = xml[after_open..].find(&close)? + after_open;
    let cleaned = strip_html_tags(&xml[after_open..close_idx]);
    let trimmed = cleaned.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn parse_opf_manifest(opf_xml: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    let mut cursor = opf_xml;
    while let Some(pos) = cursor.find("<item ") {
        let rest = &cursor[pos..];
        let Some(end) = rest.find('>') else {
            break;
        };
        let tag = &rest[..=end];
        if let (Some(id), Some(href)) = (extract_attr(tag, "id"), extract_attr(tag, "href")) {
            map.insert(id, href);
        }
        cursor = &rest[end + 1..];
    }
    map
}

fn parse_opf_spine(opf_xml: &str) -> Vec<String> {
    let mut ids = Vec::new();
    let mut cursor = opf_xml;
    while let Some(pos) = cursor.find("<itemref ") {
        let rest = &cursor[pos..];
        let Some(end) = rest.find('>') else {
            break;
        };
        let tag = &rest[..=end];
        if let Some(idref) = extract_attr(tag, "idref") {
            ids.push(idref);
        }
        cursor = &rest[end + 1..];
    }
    ids
}

fn extract_xhtml_paragraphs(xhtml: &str) -> Vec<String> {
    let mut paragraphs = Vec::new();
    let mut cursor = xhtml;
    while let Some(pos) = cursor.find("<p") {
        let rest = &cursor[pos..];
        let Some(gt) = rest.find('>') else {
            break;
        };
        let body = &rest[gt + 1..];
        let Some(close) = body.find("</p>") else {
            break;
        };
        let text = strip_html_tags(&body[..close]).trim().to_string();
        if !text.is_empty() {
            paragraphs.push(text);
        }
        cursor = &body[close + 4..];
    }
    if paragraphs.is_empty() {
        let fallback = strip_html_tags(xhtml).trim().to_string();
        if !fallback.is_empty() {
            paragraphs.push(fallback);
        }
    }
    paragraphs
}

fn strip_html_tags(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut in_tag = false;
    for ch in input.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(ch),
            _ => {}
        }
    }
    out.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
}

/// Natural multi-volume sorter supporting Latin digits (`Vol 2 < Vol 10`), Arabic-Indic digits
/// (`المجلد ٢ < المجلد ١٠`), and Japanese part markers (`上 < 中 < 下`, `前編 < 後編`).
pub fn sort_novel_volumes(volumes: &mut [String]) {
    volumes.sort_by(|a, b| compare_volume_names(a, b));
}

pub fn compare_volume_names(a: &str, b: &str) -> Ordering {
    let (a_base, a_rank) = strip_cjk_part_marker(a);
    let (b_base, b_rank) = strip_cjk_part_marker(b);
    match natural_cmp(a_base, b_base) {
        Ordering::Equal => a_rank.cmp(&b_rank).then_with(|| a.cmp(b)),
        other => other,
    }
}

fn strip_cjk_part_marker(name: &str) -> (&str, u8) {
    let without_ext = name.strip_suffix(".epub").unwrap_or(name).trim_end();
    let markers: &[(&str, u8)] = &[
        ("前編", 1),
        ("中編", 2),
        ("後編", 3),
        ("上", 1),
        ("中", 2),
        ("下", 3),
    ];
    for &(marker, rank) in markers {
        if let Some(prefix) = without_ext.strip_suffix(marker) {
            return (prefix.trim_end(), rank);
        }
    }
    (without_ext, 0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    fn make_epub(entries: &[(&str, &str)]) -> Vec<u8> {
        let mut buf = Vec::new();
        {
            let mut zip = ZipWriter::new(Cursor::new(&mut buf));
            for (name, content) in entries {
                zip.start_file(*name, SimpleFileOptions::default()).unwrap();
                zip.write_all(content.as_bytes()).unwrap();
            }
            zip.finish().unwrap();
        }
        buf
    }

    #[test]
    fn parses_arabic_rtl_epub_and_blocks_zip_slip() {
        let epub = make_epub(&[
            (
                "META-INF/container.xml",
                r#"<container><rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles></container>"#,
            ),
            (
                "OEBPS/content.opf",
                r#"<package>
                    <metadata>
                        <dc:title>رحلة الصحراء</dc:title>
                        <dc:creator>أحمد</dc:creator>
                        <dc:language>ar</dc:language>
                    </metadata>
                    <manifest>
                        <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
                    </manifest>
                    <spine><itemref idref="ch1"/></spine>
                </package>"#,
            ),
            (
                "OEBPS/ch1.xhtml",
                r#"<html><body><h1>الفصل الأول</h1><p>بدأت الرحلة عند الفجر.</p><p>كانت الرياح هادئة.</p></body></html>"#,
            ),
        ]);

        let vol = parse_epub_bytes(&epub).unwrap();
        assert_eq!(vol.title, "رحلة الصحراء");
        assert_eq!(vol.author.as_deref(), Some("أحمد"));
        assert!(vol.is_rtl);
        assert_eq!(vol.chapters.len(), 1);
        assert_eq!(vol.chapters[0].title, "الفصل الأول");
        assert_eq!(vol.chapters[0].paragraphs.len(), 2);

        let evil = make_epub(&[("../escape.xhtml", "bad")]);
        assert!(matches!(
            parse_epub_bytes(&evil),
            Err(NovelError::UnsafePath(_))
        ));
    }

    #[test]
    fn natural_volume_sorting_orders_latin_arabic_and_japanese_parts() {
        let mut vols = vec![
            "Series Vol 10.epub".to_string(),
            "Series Vol 2.epub".to_string(),
            "Series Vol 1.epub".to_string(),
        ];
        sort_novel_volumes(&mut vols);
        assert_eq!(
            vols,
            vec!["Series Vol 1.epub", "Series Vol 2.epub", "Series Vol 10.epub"]
        );

        let mut jp = vec![
            "異世界 下.epub".to_string(),
            "異世界 上.epub".to_string(),
            "異世界 中.epub".to_string(),
        ];
        sort_novel_volumes(&mut jp);
        assert_eq!(
            jp,
            vec!["異世界 上.epub", "異世界 中.epub", "異世界 下.epub"]
        );

        let mut ar = vec!["الرواية ١٠.epub".to_string(), "الرواية ٢.epub".to_string()];
        sort_novel_volumes(&mut ar);
        assert_eq!(ar, vec!["الرواية ٢.epub", "الرواية ١٠.epub"]);
    }
}
