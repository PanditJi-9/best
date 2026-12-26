//! Text & speech-bubble detector contracts + RT-DETR v4-S coordinate mapping & NMS.

use serde::{Deserialize, Serialize};

use crate::error::EngineResult;
use crate::model_spec::ModelSpec;

/// Raw image frame handed to detection/segmentation backends without tying them to Flutter.
#[derive(Debug, Clone)]
pub struct PreparedImage {
    pub width: u32,
    pub height: u32,
    pub channels: u8,
    pub pixels: Vec<u8>,
}

/// Semantic class emitted by comic text/bubble detectors (verified against ogkalu README).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RegionCategory {
    /// Class 0: speech balloon outline.
    Bubble,
    /// Class 1: dialogue/text inside a balloon.
    TextInsideBubble,
    /// Class 2: narration, captions, or SFX outside balloons.
    TextOutsideBubble,
}

impl RegionCategory {
    pub fn from_class_id(id: i64) -> Option<Self> {
        match id {
            0 => Some(Self::Bubble),
            1 => Some(Self::TextInsideBubble),
            2 => Some(Self::TextOutsideBubble),
            _ => None,
        }
    }
}

/// Axis-aligned pixel bounding box in original image coordinates.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PixelRect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl PixelRect {
    pub fn x2(self) -> f32 {
        self.x + self.w.max(0.0)
    }
    pub fn y2(self) -> f32 {
        self.y + self.h.max(0.0)
    }
    pub fn area(self) -> f32 {
        self.w.max(0.0) * self.h.max(0.0)
    }
    pub fn center(self) -> (f32, f32) {
        (self.x + self.w * 0.5, self.y + self.h * 0.5)
    }
    pub fn intersection(self, other: Self) -> f32 {
        let ix0 = self.x.max(other.x);
        let iy0 = self.y.max(other.y);
        let ix1 = self.x2().min(other.x2());
        let iy1 = self.y2().min(other.y2());
        (ix1 - ix0).max(0.0) * (iy1 - iy0).max(0.0)
    }
    pub fn iou(self, other: Self) -> f32 {
        let inter = self.intersection(other);
        let union = self.area() + other.area() - inter;
        if union <= 1e-6 {
            0.0
        } else {
            inter / union
        }
    }
    pub fn expand_clamped(self, pad_ratio: f32, max_w: u32, max_h: u32) -> Self {
        let px = (self.w * pad_ratio).max(2.0);
        let py = (self.h * pad_ratio).max(2.0);
        let nx = (self.x - px).max(0.0);
        let ny = (self.y - py).max(0.0);
        let nx2 = (self.x2() + px).min(max_w as f32);
        let ny2 = (self.y2() + py).min(max_h as f32);
        Self {
            x: nx,
            y: ny,
            w: (nx2 - nx).max(1.0),
            h: (ny2 - ny).max(1.0),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DetectedRegion {
    pub region_id: String,
    pub category: RegionCategory,
    pub rect: PixelRect,
    pub confidence: f32,
    #[serde(default)]
    pub polygon: Option<Vec<(f32, f32)>>,
    #[serde(default)]
    pub reading_order: Option<u32>,
    #[serde(default)]
    pub is_vertical: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct DetectionOptions {
    pub confidence_threshold: f32,
    pub nms_iou_threshold: f32,
    pub crop_pad_ratio: f32,
    pub include_bubbles: bool,
    pub include_outside_text: bool,
}

impl Default for DetectionOptions {
    fn default() -> Self {
        Self {
            confidence_threshold: 0.35,
            nms_iou_threshold: 0.65,
            crop_pad_ratio: 0.08,
            include_bubbles: true,
            include_outside_text: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DetectorCapabilities {
    pub supports_bubbles: bool,
    pub supports_text_inside: bool,
    pub supports_text_outside: bool,
    pub supports_polygons: bool,
    pub input_width: u32,
    pub input_height: u32,
}

pub trait TextDetector: Send {
    fn initialize(&mut self, model: &ModelSpec) -> EngineResult<()>;

    fn detect(
        &mut self,
        image: &PreparedImage,
        options: &DetectionOptions,
    ) -> EngineResult<Vec<DetectedRegion>>;

    fn unload(&mut self) -> EngineResult<()>;

    fn capabilities(&self) -> DetectorCapabilities;
}

/// Verified preprocessing and tensor contract for `ogkalu/comic-text-and-bubble-detector`
/// (`detector-v4-s_int8.onnx` / RT-DETR v4-S INT8).
///
/// Preprocessing (per upstream `README.md` and `preprocessor_config.json`): images are resized
/// directly to `640x640` (no crop, no letterbox padding) with `do_normalize = false` and
/// `rescale_factor = 1/255`.
///
/// Verified ONNX tensors (ARM64 ORT 1.32.0):
/// - Inputs: `images: [B, 3, 640, 640] float32` and `orig_target_sizes: [B, 2] int64` ordered as
///   **`[orig_w, orig_h]`** (not `[orig_h, orig_w]`).
/// - Outputs: `labels: [1, 300] int64` (0=bubble, 1=text_inside_bubble, 2=text_outside_bubble),
///   `boxes: [B, 300, 4] float32` (`[x1, y1, x2, y2]`), and `scores: [1, 300] float32`.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct RtDetrV4Config {
    pub input_size: u32,
    pub rescale_factor: f32,
}

impl Default for RtDetrV4Config {
    fn default() -> Self {
        Self {
            input_size: 640,
            rescale_factor: 1.0 / 255.0,
        }
    }
}

impl RtDetrV4Config {
    /// Maps model-space `[x1, y1, x2, y2]` coordinates (`0..input_size`) back to original pixels.
    pub fn restore_xyxy(self, x1: f32, y1: f32, x2: f32, y2: f32, orig_w: u32, orig_h: u32) -> PixelRect {
        let sx = (orig_w as f32) / (self.input_size as f32);
        let sy = (orig_h as f32) / (self.input_size as f32);
        let rx1 = (x1.min(x2) * sx).clamp(0.0, orig_w as f32);
        let ry1 = (y1.min(y2) * sy).clamp(0.0, orig_h as f32);
        let rx2 = (x1.max(x2) * sx).clamp(0.0, orig_w as f32);
        let ry2 = (y1.max(y2) * sy).clamp(0.0, orig_h as f32);
        PixelRect {
            x: rx1,
            y: ry1,
            w: (rx2 - rx1).max(0.0),
            h: (ry2 - ry1).max(0.0),
        }
    }

    /// Maps normalized center-format `[cx, cy, w, h]` (`0..1`) back to original pixels.
    pub fn restore_norm_cxcywh(
        self,
        cx: f32,
        cy: f32,
        w: f32,
        h: f32,
        orig_w: u32,
        orig_h: u32,
    ) -> PixelRect {
        let x1 = ((cx - w * 0.5) * orig_w as f32).clamp(0.0, orig_w as f32);
        let y1 = ((cy - h * 0.5) * orig_h as f32).clamp(0.0, orig_h as f32);
        let x2 = ((cx + w * 0.5) * orig_w as f32).clamp(0.0, orig_w as f32);
        let y2 = ((cy + h * 0.5) * orig_h as f32).clamp(0.0, orig_h as f32);
        PixelRect {
            x: x1,
            y: y1,
            w: (x2 - x1).max(0.0),
            h: (y2 - y1).max(0.0),
        }
    }
}

/// Class-aware greedy NMS filtering for detector outputs.
pub fn apply_nms(mut regions: Vec<DetectedRegion>, options: &DetectionOptions) -> Vec<DetectedRegion> {
    regions.retain(|r| {
        if r.confidence < options.confidence_threshold || r.rect.area() <= 1.0 {
            return false;
        }
        match r.category {
            RegionCategory::Bubble => options.include_bubbles,
            RegionCategory::TextInsideBubble => true,
            RegionCategory::TextOutsideBubble => options.include_outside_text,
        }
    });
    regions.sort_by(|a, b| b.confidence.total_cmp(&a.confidence));

    let mut kept: Vec<DetectedRegion> = Vec::new();
    for cand in regions {
        let suppressed = kept
            .iter()
            .any(|k| k.category == cand.category && k.rect.iou(cand.rect) >= options.nms_iou_threshold);
        if !suppressed {
            kept.push(cand);
        }
    }
    kept
}
