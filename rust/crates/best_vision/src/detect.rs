use serde::{Deserialize, Serialize};

/// Normalized bounding box `[x, y, w, h]` in `0.0..=1.0`.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct NormRect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl NormRect {
    pub fn area(self) -> f32 {
        self.w.max(0.0) * self.h.max(0.0)
    }

    pub fn center(self) -> (f32, f32) {
        (self.x + self.w * 0.5, self.y + self.h * 0.5)
    }

    pub fn contains_point(self, px: f32, py: f32) -> bool {
        px >= self.x && px <= self.x + self.w && py >= self.y && py <= self.y + self.h
    }

    pub fn intersection_area(self, other: Self) -> f32 {
        let x0 = self.x.max(other.x);
        let y0 = self.y.max(other.y);
        let x1 = (self.x + self.w).min(other.x + other.w);
        let y1 = (self.y + self.h).min(other.y + other.h);
        (x1 - x0).max(0.0) * (y1 - y0).max(0.0)
    }

    pub fn iou(self, other: Self) -> f32 {
        let inter = self.intersection_area(other);
        let union = self.area() + other.area() - inter;
        if union <= 1e-6 {
            0.0
        } else {
            inter / union
        }
    }

    pub fn coverage_by(self, container: Self) -> f32 {
        let a = self.area();
        if a <= 1e-6 {
            0.0
        } else {
            self.intersection_area(container) / a
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DetectionKind {
    Balloon,
    Dialogue,
    Sfx,
    FreeText,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DetectionBox {
    pub id: String,
    pub rect: NormRect,
    pub kind: DetectionKind,
    pub confidence: f32,
}

/// Panelglass-inspired dual-pass cascade deduplication:
/// - Pass 1 (RT-DETR-v2 INT8): keeps conf >= 0.30 and applies IoU >= 0.90 NMS.
/// - Pass 2 (PP-OCRv6 Tiny DBNet for brush SFX): drops candidate if its center is inside
///   any Pass-1 box, >= 30% covered by Pass-1, narrower than 2% page width, or > 50% page area.
pub fn merge_dual_pass_detections(
    pass1_raw: &[DetectionBox],
    pass2_sfx_raw: &[DetectionBox],
) -> Vec<DetectionBox> {
    let mut pass1: Vec<DetectionBox> = pass1_raw
        .iter()
        .filter(|d| d.confidence >= 0.30 && d.rect.area() > 0.0)
        .cloned()
        .collect();
    pass1.sort_by(|a, b| b.confidence.total_cmp(&a.confidence));

    let mut kept: Vec<DetectionBox> = Vec::new();
    for cand in pass1 {
        let dup = kept.iter().any(|k| k.kind == cand.kind && k.rect.iou(cand.rect) >= 0.90);
        if !dup {
            kept.push(cand);
        }
    }

    for sfx in pass2_sfx_raw {
        if sfx.rect.w < 0.02 || sfx.rect.area() > 0.50 {
            continue;
        }
        let (cx, cy) = sfx.rect.center();
        let covered_by_pass1 = kept.iter().any(|k| {
            k.rect.contains_point(cx, cy) || sfx.rect.coverage_by(k.rect) >= 0.30
        });
        if !covered_by_pass1 {
            kept.push(sfx.clone());
        }
    }

    kept
}

/// Computes overlapping vertical tile windows for tall webtoons (`height > 2 * width`):
/// tile height = `1.5 * width`, overlap = `30%`.
pub fn compute_webtoon_detection_tiles(width: u32, height: u32) -> Vec<(u32, u32)> {
    if width == 0 || height == 0 {
        return Vec::new();
    }
    if height <= width.saturating_mul(2) {
        return vec![(0, height)];
    }

    let tile_h = ((width as f32) * 1.5).round().max(64.0) as u32;
    let stride = ((tile_h as f32) * 0.70).round().max(32.0) as u32;
    let mut windows = Vec::new();
    let mut y = 0u32;

    while y < height {
        let end = (y.saturating_add(tile_h)).min(height);
        windows.push((y, end));
        if end == height {
            break;
        }
        y = y.saturating_add(stride);
    }
    windows
}

/// Two-stage MST-style reading order sort:
/// Groups nearby regions into horizontal bands (`0.75 * median_height`) and orders
/// right-to-left for manga (`is_rtl = true`) or left-to-right for comics/webtoons.
pub fn sort_reading_order(boxes: &mut [DetectionBox], is_rtl: bool) {
    if boxes.len() <= 1 {
        return;
    }
    let mut heights: Vec<f32> = boxes.iter().map(|b| b.rect.h).collect();
    heights.sort_by(f32::total_cmp);
    let median_h = heights[heights.len() / 2].max(0.01);
    let band_threshold = median_h * 0.75;

    boxes.sort_by(|a, b| {
        let dy = a.rect.y - b.rect.y;
        if dy.abs() > band_threshold {
            a.rect.y.total_cmp(&b.rect.y)
        } else if is_rtl {
            b.rect.x.total_cmp(&a.rect.x)
        } else {
            a.rect.x.total_cmp(&b.rect.x)
        }
    });
}
