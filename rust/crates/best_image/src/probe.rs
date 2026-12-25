use std::path::Path;

use image::ImageReader;
use serde::{Deserialize, Serialize};

use crate::error::{ImageError, Result};

/// Maximum decoded image budget (40 megapixels ≈ 160 MB RGBA).
pub const MAX_PIXELS: u64 = 40_000_000;

/// Header-only dimensions read without allocating any pixel buffer.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProbedDimensions {
    pub width: u32,
    pub height: u32,
}

impl ProbedDimensions {
    pub fn total_pixels(self) -> u64 {
        u64::from(self.width) * u64::from(self.height)
    }

    pub fn megapixels(self) -> f64 {
        (self.total_pixels() as f64) / 1_000_000.0
    }

    pub fn aspect_height_over_width(self) -> f64 {
        f64::from(self.height) / f64::from(self.width.max(1))
    }

    pub fn is_webtoon_strip(self) -> bool {
        self.height > 3_840 && self.aspect_height_over_width() > 5.0
    }
}

/// Validates dimensions against the 40 MPx cap **before** decoding pixel data.
pub fn enforce_pixel_guard(width: u32, height: u32) -> Result<ProbedDimensions> {
    if width == 0 || height == 0 {
        return Err(ImageError::InvalidDimensions { width, height });
    }
    let dims = ProbedDimensions { width, height };
    if dims.total_pixels() > MAX_PIXELS {
        return Err(ImageError::ExceedsMaxMegapixels {
            width,
            height,
            megapixels: dims.megapixels(),
        });
    }
    Ok(dims)
}

/// Reads width & height from image headers only, rejecting >40 MPx images before decode.
pub fn probe_dimensions(path: &Path) -> Result<ProbedDimensions> {
    let reader = ImageReader::open(path)?.with_guessed_format()?;
    let (width, height) = reader.into_dimensions()?;
    enforce_pixel_guard(width, height)
}

/// Classification produced by the non-disruptive 4 s adaptive reader probe.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AdaptiveReadingMode {
    ContinuousTtb,
    Paged,
    Undetermined,
}

/// VeneraX-inspired adaptive mode prober:
/// - Skips cover (index 0) when >= 4 pages exist.
/// - Probes up to 5 body pages.
/// - Needs >= 3 valid samples.
/// - >= 80% tall strips (h/w >= 2.4) OR >= 80% shallow uniform slices (h/w <= 0.45, width spread <= 10%)
///   yields `ContinuousTtb`.
/// - >= 80% standard pages (h/w <= 2.0) yields `Paged`.
pub fn probe_adaptive_mode(pages: &[ProbedDimensions]) -> AdaptiveReadingMode {
    if pages.len() < 4 {
        return AdaptiveReadingMode::Undetermined;
    }

    let sample: &[ProbedDimensions] = &pages[1..pages.len().min(6)];
    if sample.len() < 3 {
        return AdaptiveReadingMode::Undetermined;
    }

    let total = sample.len() as f64;
    let tall_count = sample
        .iter()
        .filter(|d| d.aspect_height_over_width() >= 2.4)
        .count() as f64;

    if tall_count / total >= 0.80 {
        return AdaptiveReadingMode::ContinuousTtb;
    }

    let shallow_count = sample
        .iter()
        .filter(|d| d.aspect_height_over_width() <= 0.45)
        .count() as f64;
    let min_w = sample.iter().map(|d| d.width).min().unwrap_or(1) as f64;
    let max_w = sample.iter().map(|d| d.width).max().unwrap_or(1) as f64;
    let width_uniform = (max_w - min_w) / max_w.max(1.0) <= 0.10;

    if shallow_count / total >= 0.80 && width_uniform {
        return AdaptiveReadingMode::ContinuousTtb;
    }

    let paged_count = sample
        .iter()
        .filter(|d| d.aspect_height_over_width() <= 2.0)
        .count() as f64;

    if paged_count / total >= 0.80 {
        return AdaptiveReadingMode::Paged;
    }

    AdaptiveReadingMode::Undetermined
}
