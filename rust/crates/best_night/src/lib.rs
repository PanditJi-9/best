//! Phase 9 — Optical Comfort, GPU Enhancement Parameters & Optional BYOM Night-Read Governance.
//!
//! - **Tier 1 (`[SAFE_COMMERCIAL]`, zero ML weights):** Unsharp/clarity/contrast preset clamping,
//!   warm/sepia/AMOLED/dim-red tinting (0.10–0.85), smart edge-color matting, and vector ink
//!   adaptation so translated Arabic/global bubbles remain crisp in dark or tinted modes.
//! - **Tier 2 (Optional BYOM Night-Read Slot):** Rule-versioned single-pass Standard/More
//!   storage, 3.5 MPx processing scale cap, and concurrency yielding (`3 -> 1` while translation
//!   runs). **Zero** Manga109/AGPL/non-commercial weights are ever bundled.

use image::RgbaImage;
use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Current single-pass night-read rule version stamped onto cached outputs.
pub const NIGHT_RULE_VERSION: u32 = 1;

/// Maximum pixel budget for optional Tier-2 night-read processing (3.5 MPx).
pub const MAX_NIGHT_PIXELS: u64 = 3_500_000;

/// Errors emitted by optical comfort or BYOM night-read governance.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum NightError {
    #[error("invalid image dimensions: {0}x{1}")]
    InvalidDimensions(u32, u32),
}

/// Supported Tier-1 optical tint presets (zero ML weights).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TintMode {
    None,
    Warm,
    Sepia,
    Amoled,
    DimRed,
}

/// Tier-1 Impeller fragment shader & optical comfort configuration.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct OpticalPreset {
    pub unsharp_strength: f32,
    pub clarity: f32,
    pub contrast: f32,
    pub tint: TintMode,
    pub tint_intensity: f32,
    pub e_ink_mode: bool,
    pub smart_edge_matting: bool,
}

impl Default for OpticalPreset {
    fn default() -> Self {
        Self {
            unsharp_strength: 0.15,
            clarity: 0.10,
            contrast: 1.0,
            tint: TintMode::None,
            tint_intensity: 0.35,
            e_ink_mode: false,
            smart_edge_matting: true,
        }
    }
}

impl OpticalPreset {
    /// Clamps all shader parameters to safe, glare-free ranges (`tint_intensity` in `0.10..=0.85`).
    pub fn clamped(self) -> Self {
        let tint_intensity = if self.tint == TintMode::None {
            0.0
        } else {
            self.tint_intensity.clamp(0.10, 0.85)
        };
        Self {
            unsharp_strength: self.unsharp_strength.clamp(0.0, 1.0),
            clarity: self.clarity.clamp(0.0, 1.0),
            contrast: self.contrast.clamp(0.5, 1.5),
            tint: self.tint,
            tint_intensity,
            e_ink_mode: self.e_ink_mode,
            smart_edge_matting: self.smart_edge_matting,
        }
    }
}

/// Adaptive vector ink colors for live HarfBuzz translated bubbles.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct VectorInkPalette {
    pub bubble_bg_argb: u32,
    pub text_ink_argb: u32,
    pub outline_argb: u32,
}

/// Adapts vector typeset ink & bubble fill so Arabic/global text stays crisp across themes.
pub fn adapt_vector_ink_colors(tint: TintMode, e_ink_mode: bool) -> VectorInkPalette {
    if e_ink_mode {
        return VectorInkPalette {
            bubble_bg_argb: 0xFF_FFFFFF,
            text_ink_argb: 0xFF_000000,
            outline_argb: 0xFF_000000,
        };
    }
    match tint {
        TintMode::None => VectorInkPalette {
            bubble_bg_argb: 0xF5_FFFFFF,
            text_ink_argb: 0xFF_111114,
            outline_argb: 0x26_000000,
        },
        TintMode::Warm => VectorInkPalette {
            bubble_bg_argb: 0xF5_F8EFE0,
            text_ink_argb: 0xFF_1E1810,
            outline_argb: 0x2E_4A3820,
        },
        TintMode::Sepia => VectorInkPalette {
            bubble_bg_argb: 0xF5_EFE2C8,
            text_ink_argb: 0xFF_2B2014,
            outline_argb: 0x33_594228,
        },
        TintMode::Amoled => VectorInkPalette {
            bubble_bg_argb: 0xF0_0F1115,
            text_ink_argb: 0xFF_EFECE6,
            outline_argb: 0x38_FFFFFF,
        },
        TintMode::DimRed => VectorInkPalette {
            bubble_bg_argb: 0xF0_1A0D0D,
            text_ink_argb: 0xFF_F4D6CF,
            outline_argb: 0x38_E57373,
        },
    }
}

/// Samples the outer 1-pixel perimeter of a page image to produce a matching sidebar matte color.
pub fn sample_smart_edge_matting(img: &RgbaImage) -> [u8; 4] {
    let (w, h) = img.dimensions();
    if w == 0 || h == 0 {
        return [18, 18, 22, 255];
    }

    let mut r_sum: u64 = 0;
    let mut g_sum: u64 = 0;
    let mut b_sum: u64 = 0;
    let mut count: u64 = 0;

    let mut add_px = |x: u32, y: u32| {
        let px = img.get_pixel(x, y).0;
        r_sum += u64::from(px[0]);
        g_sum += u64::from(px[1]);
        b_sum += u64::from(px[2]);
        count += 1;
    };

    for x in 0..w {
        add_px(x, 0);
        if h > 1 {
            add_px(x, h - 1);
        }
    }
    for y in 1..h.saturating_sub(1) {
        add_px(0, y);
        if w > 1 {
            add_px(w - 1, y);
        }
    }

    if count == 0 {
        return [18, 18, 22, 255];
    }

    [
        (r_sum / count) as u8,
        (g_sum / count) as u8,
        (b_sum / count) as u8,
        255,
    ]
}

/// Tier-2 optional BYOM night-read darkening strength.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NightReadLevel {
    Standard,
    More,
}

/// User-supplied BYOM descriptor for the optional Tier-2 night-read slot.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ByomNightModelDescriptor {
    pub model_id: String,
    pub sha256: String,
    pub license_tag: String,
    pub weights_present: bool,
}

/// Runtime state of the optional Tier-2 BYOM night-read engine.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NightReadStatus {
    ModelMissing,
    Ready { model_id: String, sha256: String },
    RejectedLicense { reason: String },
}

/// Governance gate ensuring zero Manga109/AGPL weights are bundled or loaded implicitly.
pub struct NightReadGovernance;

impl NightReadGovernance {
    /// Evaluates whether a user-imported BYOM night-read model may run.
    pub fn evaluate(descriptor: Option<&ByomNightModelDescriptor>) -> NightReadStatus {
        let Some(desc) = descriptor else {
            return NightReadStatus::ModelMissing;
        };
        if !desc.weights_present || desc.sha256.len() != 64 {
            return NightReadStatus::ModelMissing;
        }
        let lower_license = desc.license_tag.to_ascii_lowercase();
        let lower_id = desc.model_id.to_ascii_lowercase();
        let forbidden = ["gpl", "agpl", "manga109", "non-commercial", "non_commercial"];
        if forbidden
            .iter()
            .any(|tok| lower_license.contains(tok) || lower_id.contains(tok))
        {
            return NightReadStatus::RejectedLicense {
                reason: format!(
                    "Model '{}' carries a non-commercial/copyleft marker ('{}') prohibited by the commercial license gate.",
                    desc.model_id, desc.license_tag
                ),
            };
        }
        NightReadStatus::Ready {
            model_id: desc.model_id.clone(),
            sha256: desc.sha256.clone(),
        }
    }

    /// Computes aspect-preserving processing dimensions capped at `MAX_NIGHT_PIXELS` (3.5 MPx).
    pub fn compute_processing_dimensions(
        width: u32,
        height: u32,
    ) -> Result<(u32, u32), NightError> {
        if width == 0 || height == 0 {
            return Err(NightError::InvalidDimensions(width, height));
        }
        let pixels = u64::from(width) * u64::from(height);
        if pixels <= MAX_NIGHT_PIXELS {
            return Ok((width, height));
        }
        let scale = (MAX_NIGHT_PIXELS as f64 / pixels as f64).sqrt();
        let out_w = ((f64::from(width) * scale).floor() as u32).max(1);
        let out_h = ((f64::from(height) * scale).floor() as u32).max(1);
        Ok((out_w, out_h))
    }

    /// Returns true if a cached Tier-2 night-read output predates `NIGHT_RULE_VERSION`.
    pub fn is_cached_output_stale(cached_rule_version: u32) -> bool {
        cached_rule_version != NIGHT_RULE_VERSION
    }

    /// Concurrency yielding policy: drops night-read workers from `3 -> 1` while translation runs.
    pub fn recommended_workers(translation_active: bool) -> usize {
        if translation_active {
            1
        } else {
            3
        }
    }
}

/// Single-pass Tier-2 night-read output bundle.
/// Omits `more_bytes` when identical to `standard_bytes` to avoid duplicate cache writes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SinglePassNightOutputs {
    pub standard_bytes: Vec<u8>,
    pub more_bytes: Option<Vec<u8>>,
    pub rule_version: u32,
}

/// Stores Standard and optional More outputs without modifying original page assets.
pub fn pack_single_pass_outputs(
    standard_bytes: Vec<u8>,
    more_bytes: Vec<u8>,
) -> SinglePassNightOutputs {
    let distinct_more = if more_bytes == standard_bytes {
        None
    } else {
        Some(more_bytes)
    };
    SinglePassNightOutputs {
        standard_bytes,
        more_bytes: distinct_more,
        rule_version: NIGHT_RULE_VERSION,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::Rgba;

    #[test]
    fn optical_preset_clamps_ranges_and_adapts_vector_ink() {
        let preset = OpticalPreset {
            unsharp_strength: 2.5,
            clarity: -0.4,
            contrast: 3.0,
            tint: TintMode::Amoled,
            tint_intensity: 0.99,
            e_ink_mode: false,
            smart_edge_matting: true,
        }
        .clamped();

        assert!((preset.unsharp_strength - 1.0).abs() < f32::EPSILON);
        assert!((preset.clarity - 0.0).abs() < f32::EPSILON);
        assert!((preset.contrast - 1.5).abs() < f32::EPSILON);
        assert!((preset.tint_intensity - 0.85).abs() < f32::EPSILON);

        let none_preset = OpticalPreset {
            tint: TintMode::None,
            tint_intensity: 0.50,
            ..OpticalPreset::default()
        }
        .clamped();
        assert!((none_preset.tint_intensity - 0.0).abs() < f32::EPSILON);

        let amoled = adapt_vector_ink_colors(TintMode::Amoled, false);
        assert_eq!(amoled.bubble_bg_argb, 0xF0_0F1115);
        assert_eq!(amoled.text_ink_argb, 0xFF_EFECE6);

        let e_ink = adapt_vector_ink_colors(TintMode::DimRed, true);
        assert_eq!(e_ink.bubble_bg_argb, 0xFF_FFFFFF);
        assert_eq!(e_ink.text_ink_argb, 0xFF_000000);
    }

    #[test]
    fn smart_edge_matting_averages_page_perimeter() {
        let mut img = RgbaImage::from_pixel(10, 10, Rgba([20, 20, 20, 255]));
        for x in 0..10 {
            img.put_pixel(x, 0, Rgba([240, 230, 210, 255]));
            img.put_pixel(x, 9, Rgba([240, 230, 210, 255]));
        }
        for y in 0..10 {
            img.put_pixel(0, y, Rgba([240, 230, 210, 255]));
            img.put_pixel(9, y, Rgba([240, 230, 210, 255]));
        }

        assert_eq!(sample_smart_edge_matting(&img), [240, 230, 210, 255]);
    }

    #[test]
    fn byom_night_read_governance_scale_cap_single_pass_and_yielding() {
        // Disabled by default (zero bundled weights).
        assert_eq!(
            NightReadGovernance::evaluate(None),
            NightReadStatus::ModelMissing
        );

        let valid_sha = "a".repeat(64);
        // Rejects Manga109 / AGPL models.
        let blocked = ByomNightModelDescriptor {
            model_id: "yolo11-manga109-seg".into(),
            sha256: valid_sha.clone(),
            license_tag: "AGPL-3.0".into(),
            weights_present: true,
        };
        assert!(matches!(
            NightReadGovernance::evaluate(Some(&blocked)),
            NightReadStatus::RejectedLicense { .. }
        ));

        // Accepts clean user-supplied BYOM model.
        let clean = ByomNightModelDescriptor {
            model_id: "user-clean-segmenter".into(),
            sha256: valid_sha.clone(),
            license_tag: "Apache-2.0".into(),
            weights_present: true,
        };
        assert_eq!(
            NightReadGovernance::evaluate(Some(&clean)),
            NightReadStatus::Ready {
                model_id: "user-clean-segmenter".into(),
                sha256: valid_sha,
            }
        );

        // 3.5 MPx scale cap.
        let (sw, sh) = NightReadGovernance::compute_processing_dimensions(3000, 4000).unwrap();
        assert!(u64::from(sw) * u64::from(sh) <= MAX_NIGHT_PIXELS);
        assert_eq!(
            NightReadGovernance::compute_processing_dimensions(1200, 1800).unwrap(),
            (1200, 1800)
        );

        // Rule staleness & concurrency yielding.
        assert!(NightReadGovernance::is_cached_output_stale(0));
        assert!(!NightReadGovernance::is_cached_output_stale(
            NIGHT_RULE_VERSION
        ));
        assert_eq!(NightReadGovernance::recommended_workers(false), 3);
        assert_eq!(NightReadGovernance::recommended_workers(true), 1);

        // Single-pass deduplication omits More when identical to Standard.
        let identical = pack_single_pass_outputs(vec![1, 2, 3], vec![1, 2, 3]);
        assert!(identical.more_bytes.is_none());
        let distinct = pack_single_pass_outputs(vec![1, 2, 3], vec![4, 5, 6]);
        assert_eq!(distinct.more_bytes, Some(vec![4, 5, 6]));
    }
}
