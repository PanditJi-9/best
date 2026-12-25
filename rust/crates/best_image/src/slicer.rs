use std::path::{Path, PathBuf};

use image::{DynamicImage, GenericImageView, ImageFormat, RgbaImage};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::error::Result;
use crate::probe::enforce_pixel_guard;

/// Default GPU-safe tile height cap for continuous webtoon rendering.
pub const DEFAULT_MAX_TILE_HEIGHT: u32 = 2048;

/// A single sliced tile within a unified virtual webtoon coordinate space.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SlicedTile {
    pub slice_index: u32,
    pub y_offset_px: u32,
    pub width_px: u32,
    pub height_px: u32,
    pub tile_path: PathBuf,
}

/// Computes SHA-256 lowercase hex digest of bytes.
pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

/// Normalizes an image to 8-bit sRGB RGBA.
/// For images already in sRGB (standard RGB8/RGBA8), preserves layout without re-quantizing.
pub fn normalize_to_srgb(img: &DynamicImage) -> RgbaImage {
    img.to_rgba8()
}

/// Computes mean luminance variance of a single horizontal row (0..height).
fn row_luma_variance(img: &RgbaImage, y: u32) -> f32 {
    let width = img.width();
    if width == 0 {
        return 0.0;
    }
    let step = (width / 128).max(1);
    let mut sum = 0.0_f64;
    let mut sum_sq = 0.0_f64;
    let mut count = 0.0_f64;

    let mut x = 0;
    while x < width {
        let p = img.get_pixel(x, y);
        let luma = 0.299 * f64::from(p[0]) + 0.587 * f64::from(p[1]) + 0.114 * f64::from(p[2]);
        sum += luma;
        sum_sq += luma * luma;
        count += 1.0;
        x += step;
    }

    if count <= 1.0 {
        return 0.0;
    }
    let mean = sum / count;
    ((sum_sq / count) - (mean * mean)).max(0.0) as f32
}

/// Chooses blank-gutter cut positions so tiles never exceed `max_tile_height`
/// and prefer cutting cleanly between comic panels rather than through speech bubbles.
pub fn find_gutter_cuts(img: &RgbaImage, max_tile_height: u32) -> Vec<u32> {
    let h = img.height();
    let max_h = max_tile_height.max(64);
    if h <= max_h {
        return vec![0, h];
    }

    let mut cuts = vec![0u32];
    let mut cursor = 0u32;

    while cursor + max_h < h {
        let target = cursor + max_h;
        // Search backwards up to 25% of max_tile_height for the cleanest blank gutter.
        let search_back = (max_h / 4).max(16);
        let start = target.saturating_sub(search_back).max(cursor + max_h / 2);

        let mut best_y = target;
        let mut best_var = f32::MAX;

        for y in start..=target {
            let var = row_luma_variance(img, y);
            if var < best_var {
                best_var = var;
                best_y = y;
                if var <= 0.5 {
                    // Near-perfect flat gutter row found.
                    break;
                }
            }
        }

        cuts.push(best_y);
        cursor = best_y;
    }

    if *cuts.last().unwrap_or(&0) < h {
        cuts.push(h);
    }
    cuts
}

/// Slices an image into GPU-safe disk-cached tiles at blank panel gutters.
pub fn slice_image_to_disk(
    img: &RgbaImage,
    asset_sha256: &str,
    cache_dir: &Path,
    max_tile_height: u32,
) -> Result<Vec<SlicedTile>> {
    let (width, height) = img.dimensions();
    enforce_pixel_guard(width, height)?;

    let cuts = find_gutter_cuts(img, max_tile_height);
    let tile_dir = cache_dir.join("tiles").join(asset_sha256);
    std::fs::create_dir_all(&tile_dir)?;

    let mut tiles = Vec::with_capacity(cuts.len().saturating_sub(1));
    for (idx, pair) in cuts.windows(2).enumerate() {
        let y0 = pair[0];
        let y1 = pair[1];
        let slice_h = y1.saturating_sub(y0);
        if slice_h == 0 {
            continue;
        }

        let sub = img.view(0, y0, width, slice_h).to_image();
        let tile_path = tile_dir.join(format!("slice_{idx:03}.png"));
        sub.save_with_format(&tile_path, ImageFormat::Png)?;

        tiles.push(SlicedTile {
            slice_index: idx as u32,
            y_offset_px: y0,
            width_px: width,
            height_px: slice_h,
            tile_path,
        });
    }

    Ok(tiles)
}
