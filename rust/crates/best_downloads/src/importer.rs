use std::cmp::Ordering;
use std::io::{Cursor, Read};
use std::path::{Component, Path};

use serde::{Deserialize, Serialize};
use zip::ZipArchive;

use crate::error::{DownloadError, Result};

pub const MAX_ARCHIVE_BYTES: u64 = 256 * 1024 * 1024;
pub const MAX_ARCHIVE_ENTRY_BYTES: u64 = 200 * 1024 * 1024;
pub const MAX_EXPANSION_RATIO: u64 = 100;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SniffedFormat {
    ZipCbz,
    SevenZip,
    Pdf,
    Png,
    Jpeg,
    Webp,
    Gif,
    Unknown,
}

/// Content-sniffs magic bytes instead of trusting file extensions.
pub fn sniff_magic_format(header: &[u8]) -> SniffedFormat {
    if header.len() >= 4 && &header[..4] == b"PK\x03\x04" {
        SniffedFormat::ZipCbz
    } else if header.len() >= 6 && header[..6] == [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C] {
        SniffedFormat::SevenZip
    } else if header.len() >= 4 && &header[..4] == b"%PDF" {
        SniffedFormat::Pdf
    } else if header.len() >= 8 && header[..8] == [0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]
    {
        SniffedFormat::Png
    } else if header.len() >= 3 && header[..3] == [0xFF, 0xD8, 0xFF] {
        SniffedFormat::Jpeg
    } else if header.len() >= 12 && &header[..4] == b"RIFF" && &header[8..12] == b"WEBP" {
        SniffedFormat::Webp
    } else if header.len() >= 4 && &header[..4] == b"GIF8" {
        SniffedFormat::Gif
    } else {
        SniffedFormat::Unknown
    }
}

/// Rejects absolute paths, drive letters, and `..` traversal components (zip-slip guard).
pub fn validate_safe_archive_path(raw: &str) -> Result<String> {
    let normalized = raw.replace('\\', "/");
    if normalized.starts_with('/') || normalized.contains(':') {
        return Err(DownloadError::UnsafeArchivePath(raw.to_string()));
    }
    let path = Path::new(&normalized);
    for comp in path.components() {
        match comp {
            Component::ParentDir | Component::RootDir | Component::Prefix(_) => {
                return Err(DownloadError::UnsafeArchivePath(raw.to_string()));
            }
            _ => {}
        }
    }
    Ok(normalized)
}

/// Compares page names naturally (`page 2` before `page 10`, supports Arabic-Indic digits).
pub fn natural_cmp(a: &str, b: &str) -> Ordering {
    let mut ai = a.chars().peekable();
    let mut bi = b.chars().peekable();

    let to_ascii_digit = |c: char| -> Option<u32> {
        if c.is_ascii_digit() {
            c.to_digit(10)
        } else if ('\u{0660}'..='\u{0669}').contains(&c) {
            Some((c as u32) - 0x0660)
        } else {
            None
        }
    };

    loop {
        match (ai.peek().copied(), bi.peek().copied()) {
            (None, None) => return Ordering::Equal,
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(ac), Some(bc)) => {
                if to_ascii_digit(ac).is_some() && to_ascii_digit(bc).is_some() {
                    let mut an = 0u64;
                    let mut bn = 0u64;
                    while let Some(d) = ai.peek().copied().and_then(to_ascii_digit) {
                        an = an.saturating_mul(10).saturating_add(u64::from(d));
                        ai.next();
                    }
                    while let Some(d) = bi.peek().copied().and_then(to_ascii_digit) {
                        bn = bn.saturating_mul(10).saturating_add(u64::from(d));
                        bi.next();
                    }
                    match an.cmp(&bn) {
                        Ordering::Equal => continue,
                        other => return other,
                    }
                } else {
                    ai.next();
                    bi.next();
                    let cmp = ac
                        .to_lowercase()
                        .to_string()
                        .cmp(&bc.to_lowercase().to_string());
                    if cmp != Ordering::Equal {
                        return cmp;
                    }
                }
            }
        }
    }
}

/// Minimal `ComicInfo.xml` metadata parsed without pulling in heavy XML crates.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ComicInfo {
    pub series: Option<String>,
    pub title: Option<String>,
    pub number: Option<String>,
    pub writer: Option<String>,
    pub summary: Option<String>,
    pub language_iso: Option<String>,
}

fn extract_xml_tag(xml: &str, tag: &str) -> Option<String> {
    let open = format!("<{tag}>");
    let close = format!("</{tag}>");
    let start = xml.find(&open)? + open.len();
    let end = xml[start..].find(&close)? + start;
    let val = xml[start..end].trim();
    if val.is_empty() {
        None
    } else {
        Some(val.to_string())
    }
}

pub fn parse_comic_info_xml(xml: &str) -> ComicInfo {
    ComicInfo {
        series: extract_xml_tag(xml, "Series"),
        title: extract_xml_tag(xml, "Title"),
        number: extract_xml_tag(xml, "Number"),
        writer: extract_xml_tag(xml, "Writer"),
        summary: extract_xml_tag(xml, "Summary"),
        language_iso: extract_xml_tag(xml, "LanguageISO"),
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct InspectedArchive {
    pub page_entries: Vec<String>,
    pub comic_info: Option<ComicInfo>,
    pub skipped_junk: usize,
}

fn is_image_name(name: &str) -> bool {
    let lower = name.to_lowercase();
    lower.ends_with(".jpg")
        || lower.ends_with(".jpeg")
        || lower.ends_with(".jfif")
        || lower.ends_with(".png")
        || lower.ends_with(".webp")
        || lower.ends_with(".gif")
        || lower.ends_with(".avif")
}

/// Inspects a ZIP/CBZ buffer with zip-slip and decompression-bomb protections.
pub fn inspect_cbz_bytes(bytes: &[u8]) -> Result<InspectedArchive> {
    let total_archive = bytes.len() as u64;
    if total_archive > MAX_ARCHIVE_BYTES {
        return Err(DownloadError::ArchiveTooLarge {
            size_bytes: total_archive,
            max_bytes: MAX_ARCHIVE_BYTES,
        });
    }

    let cursor = Cursor::new(bytes);
    let mut archive = ZipArchive::new(cursor)?;
    let mut pages = Vec::new();
    let mut comic_info = None;
    let mut skipped_junk = 0usize;

    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        let safe_name = validate_safe_archive_path(entry.name())?;

        // Guard against decompression bombs
        let declared = entry.size();
        let compressed = entry.compressed_size().max(1);
        if declared > MAX_ARCHIVE_ENTRY_BYTES || declared / compressed > MAX_EXPANSION_RATIO {
            return Err(DownloadError::DecompressionBomb {
                name: safe_name,
                size_bytes: declared,
            });
        }

        if entry.is_dir() || safe_name.contains("__MACOSX/") || safe_name.starts_with("._") {
            skipped_junk += 1;
            continue;
        }

        if safe_name.eq_ignore_ascii_case("ComicInfo.xml")
            || safe_name.to_lowercase().ends_with("/comicinfo.xml")
        {
            let mut xml = String::new();
            entry.read_to_string(&mut xml)?;
            comic_info = Some(parse_comic_info_xml(&xml));
            continue;
        }

        if is_image_name(&safe_name) {
            pages.push(safe_name);
        } else {
            skipped_junk += 1;
        }
    }

    pages.sort_by(|a, b| natural_cmp(a, b));
    Ok(InspectedArchive {
        page_entries: pages,
        comic_info,
        skipped_junk,
    })
}
