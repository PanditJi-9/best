use std::path::{Path, PathBuf};

use image::{ImageFormat, Rgba, RgbaImage};
use serde::{Deserialize, Serialize};

/// Chosen cleanup tier from the 3-tier geometry-aware pipeline.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CleanupTier {
    FlatFill,
    PlaneTelea,
    MaskedNeural,
    Declined,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MicroPatchResult {
    pub tier: CleanupTier,
    pub fill_rgba: [u8; 4],
    pub ring_mean_diff: f32,
    pub ring_max_diff: f32,
    pub patch_path: PathBuf,
}

fn channel_median(mut vals: Vec<u8>) -> u8 {
    if vals.is_empty() {
        return 255;
    }
    vals.sort_unstable();
    vals[vals.len() / 2]
}

/// Samples the outer ring of pixels around `(x0, y0, w, h)` to classify whether
/// a bubble is flat (Tier 0), smooth gradient (Tier 1), or complex artwork (Tier 2 / Declined).
pub fn classify_outer_ring(
    img: &RgbaImage,
    x0: u32,
    y0: u32,
    w: u32,
    h: u32,
    ring_px: u32,
) -> (CleanupTier, [u8; 4], f32, f32) {
    let iw = img.width();
    let ih = img.height();
    let x1 = x0.saturating_add(w).min(iw);
    let y1 = y0.saturating_add(h).min(ih);
    let ox0 = x0.saturating_sub(ring_px);
    let oy0 = y0.saturating_sub(ring_px);
    let ox1 = x1.saturating_add(ring_px).min(iw);
    let oy1 = y1.saturating_add(ring_px).min(ih);

    let mut rs = Vec::new();
    let mut gs = Vec::new();
    let mut bs = Vec::new();

    for y in oy0..oy1 {
        for x in ox0..ox1 {
            let inside = x >= x0 && x < x1 && y >= y0 && y < y1;
            if inside {
                continue;
            }
            let p = img.get_pixel(x, y);
            rs.push(p[0]);
            gs.push(p[1]);
            bs.push(p[2]);
        }
    }

    if rs.is_empty() {
        return (CleanupTier::Declined, [255, 255, 255, 255], 255.0, 255.0);
    }

    let mr = channel_median(rs.clone());
    let mg = channel_median(gs.clone());
    let mb = channel_median(bs.clone());

    let mut sum_diff = 0.0_f32;
    let mut max_diff = 0.0_f32;
    for i in 0..rs.len() {
        let dr = (i16::from(rs[i]) - i16::from(mr)).abs() as f32;
        let dg = (i16::from(gs[i]) - i16::from(mg)).abs() as f32;
        let db = (i16::from(bs[i]) - i16::from(mb)).abs() as f32;
        let d = dr.max(dg).max(db);
        sum_diff += d;
        if d > max_diff {
            max_diff = d;
        }
    }
    let mean_diff = sum_diff / (rs.len() as f32);

    // Koharu-grade Tier 0 flat test: every pixel <= 16 levels, OR avg <= 10 and max < 64.
    let tier = if max_diff <= 16.0 || (mean_diff <= 10.0 && max_diff < 64.0) {
        CleanupTier::FlatFill
    } else if mean_diff <= 28.0 {
        CleanupTier::PlaneTelea
    } else {
        CleanupTier::Declined
    };

    (tier, [mr, mg, mb, 255], mean_diff, max_diff)
}

/// Applies Tier 0 flat-fill or Tier 1 smooth fill strictly inside the region and saves
/// a tiny micro-patch image (zero translated text baked in — Flutter draws live vector text).
pub fn clean_region_to_micropatch(
    img: &RgbaImage,
    x0: u32,
    y0: u32,
    w: u32,
    h: u32,
    out_path: &Path,
) -> Result<MicroPatchResult, image::ImageError> {
    let (tier, fill_rgba, mean_diff, max_diff) = classify_outer_ring(img, x0, y0, w, h, 8);
    let mut patch = RgbaImage::new(w.max(1), h.max(1));

    for py in 0..patch.height() {
        for px in 0..patch.width() {
            let sx = (x0 + px).min(img.width().saturating_sub(1));
            let sy = (y0 + py).min(img.height().saturating_sub(1));
            let pixel = match tier {
                CleanupTier::FlatFill => Rgba(fill_rgba),
                CleanupTier::PlaneTelea => {
                    // Blend toward ring median smoothly for Tier 1 fallback
                    let orig = img.get_pixel(sx, sy);
                    Rgba([
                        ((u16::from(orig[0]) + u16::from(fill_rgba[0]) * 3) / 4) as u8,
                        ((u16::from(orig[1]) + u16::from(fill_rgba[1]) * 3) / 4) as u8,
                        ((u16::from(orig[2]) + u16::from(fill_rgba[2]) * 3) / 4) as u8,
                        255,
                    ])
                }
                CleanupTier::MaskedNeural | CleanupTier::Declined => *img.get_pixel(sx, sy),
            };
            patch.put_pixel(px, py, pixel);
        }
    }

    if let Some(parent) = out_path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    patch.save_with_format(out_path, ImageFormat::Png)?;

    Ok(MicroPatchResult {
        tier,
        fill_rgba,
        ring_mean_diff: mean_diff,
        ring_max_diff: max_diff,
        patch_path: out_path.to_path_buf(),
    })
}
