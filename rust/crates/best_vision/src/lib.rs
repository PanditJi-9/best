pub mod cleanup;
pub mod detect;

use serde::{Deserialize, Serialize};

pub use cleanup::{
    classify_outer_ring, clean_region_to_micropatch, CleanupTier, MicroPatchResult,
};
pub use detect::{
    compute_webtoon_detection_tiles, merge_dual_pass_detections, sort_reading_order, DetectionBox,
    DetectionKind, NormRect,
};

/// Hardware execution backend chosen by the Auto-Probe parity guard.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AcceleratorBackend {
    Cpu,
    CoreMl,
    Nnapi,
    Vulkan,
}

/// Thermal/battery pause gate for local on-device inference.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum InferenceGate {
    Ready,
    PauseSevereThermal,
    PauseBatterySaver,
    PauseLowBatteryNoCharger,
}

pub fn evaluate_inference_gate(
    severe_thermal: bool,
    battery_saver: bool,
    battery_pct: u8,
    charging: bool,
) -> InferenceGate {
    if severe_thermal {
        InferenceGate::PauseSevereThermal
    } else if battery_saver {
        InferenceGate::PauseBatterySaver
    } else if battery_pct < 15 && !charging {
        InferenceGate::PauseLowBatteryNoCharger
    } else {
        InferenceGate::Ready
    }
}

/// CPU-first Auto-Probe: enables a GPU/NPU candidate ONLY when output matches the
/// CPU FP32 reference fixture within `max_abs_err` (catches Adreno FP16 corruption)
/// AND runs strictly faster than CPU.
pub fn select_accelerator_with_parity(
    candidate: AcceleratorBackend,
    cpu_ref: &[f32],
    candidate_out: &[f32],
    cpu_ms: f32,
    candidate_ms: f32,
    max_abs_err: f32,
) -> AcceleratorBackend {
    if candidate == AcceleratorBackend::Cpu || cpu_ref.len() != candidate_out.len() {
        return AcceleratorBackend::Cpu;
    }
    let parity_ok = cpu_ref
        .iter()
        .zip(candidate_out.iter())
        .all(|(a, b)| (a - b).abs() <= max_abs_err);
    if parity_ok && candidate_ms < cpu_ms {
        candidate
    } else {
        AcceleratorBackend::Cpu
    }
}

/// Greedy CTC collapse decoder (removes consecutive duplicates and blank token `0`).
pub fn ctc_greedy_collapse(indices: &[usize], blank_id: usize) -> Vec<usize> {
    let mut out = Vec::new();
    let mut prev: Option<usize> = None;
    for &idx in indices {
        if idx != blank_id && prev != Some(idx) {
            out.push(idx);
        }
        prev = Some(idx);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{Rgba, RgbaImage};

    #[test]
    fn dual_pass_keeps_brush_sfx_and_deduplicates_overlaps() {
        let p1 = vec![DetectionBox {
            id: "d1".into(),
            rect: NormRect {
                x: 0.1,
                y: 0.1,
                w: 0.3,
                h: 0.2,
            },
            kind: DetectionKind::Dialogue,
            confidence: 0.92,
        }];
        let p2 = vec![
            // Covered by p1 -> dropped
            DetectionBox {
                id: "dup".into(),
                rect: NormRect {
                    x: 0.15,
                    y: 0.12,
                    w: 0.15,
                    h: 0.10,
                },
                kind: DetectionKind::Sfx,
                confidence: 0.85,
            },
            // Too narrow (<2% width) -> dropped
            DetectionBox {
                id: "tiny".into(),
                rect: NormRect {
                    x: 0.8,
                    y: 0.5,
                    w: 0.01,
                    h: 0.05,
                },
                kind: DetectionKind::Sfx,
                confidence: 0.8,
            },
            // Valid brush SFX outside p1 -> kept!
            DetectionBox {
                id: "sfx1".into(),
                rect: NormRect {
                    x: 0.6,
                    y: 0.5,
                    w: 0.2,
                    h: 0.12,
                },
                kind: DetectionKind::Sfx,
                confidence: 0.88,
            },
        ];

        let merged = merge_dual_pass_detections(&p1, &p2);
        assert_eq!(merged.len(), 2);
        assert!(merged.iter().any(|b| b.id == "sfx1"));
    }

    #[test]
    fn auto_probe_falls_back_to_cpu_on_fp16_parity_mismatch() {
        let cpu_ref = vec![0.1, 0.5, 0.9];
        let bad_adreno = vec![0.1, 0.95, 0.9]; // corrupted FP16 output
        assert_eq!(
            select_accelerator_with_parity(
                AcceleratorBackend::Vulkan,
                &cpu_ref,
                &bad_adreno,
                100.0,
                40.0,
                0.02
            ),
            AcceleratorBackend::Cpu
        );

        let good_npu = vec![0.101, 0.499, 0.902];
        assert_eq!(
            select_accelerator_with_parity(
                AcceleratorBackend::CoreMl,
                &cpu_ref,
                &good_npu,
                100.0,
                35.0,
                0.02
            ),
            AcceleratorBackend::CoreMl
        );
    }

    #[test]
    fn tier0_flat_fill_cleans_white_bubble_and_declines_noisy_art() {
        let dir = tempfile::tempdir().expect("tempdir");
        let patch_path = dir.path().join("patches/b1.png");

        // Flat white bubble with dark text inside
        let mut flat = RgbaImage::from_pixel(100, 100, Rgba([250, 250, 250, 255]));
        for y in 40..60 {
            for x in 40..60 {
                flat.put_pixel(x, y, Rgba([10, 10, 10, 255]));
            }
        }
        let res = clean_region_to_micropatch(&flat, 35, 35, 30, 30, &patch_path).expect("patch");
        assert_eq!(res.tier, CleanupTier::FlatFill);
        assert!(res.patch_path.is_file());

        // High-variance complex artwork declines destructive erase
        let mut noisy = RgbaImage::new(100, 100);
        for y in 0..100 {
            for x in 0..100 {
                let v = if (x + y) % 2 == 0 { 0 } else { 255 };
                noisy.put_pixel(x, y, Rgba([v, 255 - v, v, 255]));
            }
        }
        let (tier, _, _, _) = classify_outer_ring(&noisy, 30, 30, 40, 40, 8);
        assert_eq!(tier, CleanupTier::Declined);
    }

    #[test]
    fn ctc_collapse_and_rtl_reading_order() {
        assert_eq!(ctc_greedy_collapse(&[0, 3, 3, 0, 5, 5, 5, 2], 0), vec![3, 5, 2]);

        let mut boxes = vec![
            DetectionBox {
                id: "left".into(),
                rect: NormRect {
                    x: 0.1,
                    y: 0.1,
                    w: 0.2,
                    h: 0.1,
                },
                kind: DetectionKind::Dialogue,
                confidence: 0.9,
            },
            DetectionBox {
                id: "right".into(),
                rect: NormRect {
                    x: 0.7,
                    y: 0.11,
                    w: 0.2,
                    h: 0.1,
                },
                kind: DetectionKind::Dialogue,
                confidence: 0.9,
            },
        ];
        sort_reading_order(&mut boxes, true);
        assert_eq!(boxes[0].id, "right");
        assert_eq!(boxes[1].id, "left");
    }

    #[test]
    fn webtoon_tiling_uses_overlap_and_inference_gate_protects_battery() {
        let tiles = compute_webtoon_detection_tiles(800, 3000);
        assert!(tiles.len() >= 3);
        assert!(tiles[1].0 < tiles[0].1, "tiles must overlap by 30%");

        assert_eq!(
            evaluate_inference_gate(true, false, 80, true),
            InferenceGate::PauseSevereThermal
        );
        assert_eq!(
            evaluate_inference_gate(false, false, 12, false),
            InferenceGate::PauseLowBatteryNoCharger
        );
        assert_eq!(
            evaluate_inference_gate(false, false, 12, true),
            InferenceGate::Ready
        );
    }
}
