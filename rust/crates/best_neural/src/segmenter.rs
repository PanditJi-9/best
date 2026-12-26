//! Optional speech-bubble segmentation contract (`BubblePop` FP16 ONNX, Apache-2.0).

use serde::{Deserialize, Serialize};

use crate::detector::{DetectedRegion, PixelRect, PreparedImage};
use crate::error::EngineResult;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BubbleMask {
    pub region_id: String,
    pub rect: PixelRect,
    pub width: u32,
    pub height: u32,
    /// Binary mask bytes (`0` = outside bubble, `255` = inside bubble).
    pub mask_bytes: Vec<u8>,
    pub confidence: f32,
}

impl BubbleMask {
    pub fn is_valid(&self) -> bool {
        self.width > 0
            && self.height > 0
            && self.mask_bytes.len() == (self.width as usize) * (self.height as usize)
            && self.confidence >= 0.0
            && self.confidence <= 1.0
    }
}

pub trait BubbleSegmenter: Send {
    fn segment(
        &mut self,
        image: &PreparedImage,
        region: &DetectedRegion,
    ) -> EngineResult<Option<BubbleMask>>;
}

/// Verified letterbox geometry and tensor contract for `letmutex/bubble-pop` (`model_fp16.onnx`).
///
/// Verified ONNX tensors (ARM64 ORT 1.32.0):
/// - Input: `image: [1, 1024, 768, 1] float16` (NHWC grayscale letterbox, `(x/255 - 0.449) / 0.226`).
/// - Output: `logits: [1, 1024, 768, 3] float16` — three **independent sigmoid channels**
///   `(mask, boundary, confidence)`, NOT 3-class softmax.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct BubblePopLetterbox {
    pub canvas_w: u32,
    pub canvas_h: u32,
    pub resized_w: u32,
    pub resized_h: u32,
    pub pad_x: u32,
    pub pad_y: u32,
    pub scale: f32,
}

impl BubblePopLetterbox {
    pub const MODEL_W: u32 = 768;
    pub const MODEL_H: u32 = 1024;
    pub const NORM_MEAN: f32 = 0.449;
    pub const NORM_STD: f32 = 0.226;

    pub fn compute(orig_w: u32, orig_h: u32) -> Self {
        let sx = (Self::MODEL_W as f32) / (orig_w.max(1) as f32);
        let sy = (Self::MODEL_H as f32) / (orig_h.max(1) as f32);
        let scale = sx.min(sy);
        let resized_w = ((orig_w as f32) * scale).round().max(1.0) as u32;
        let resized_h = ((orig_h as f32) * scale).round().max(1.0) as u32;
        let pad_x = (Self::MODEL_W.saturating_sub(resized_w)) / 2;
        let pad_y = (Self::MODEL_H.saturating_sub(resized_h)) / 2;
        Self {
            canvas_w: Self::MODEL_W,
            canvas_h: Self::MODEL_H,
            resized_w,
            resized_h,
            pad_x,
            pad_y,
            scale,
        }
    }

    /// Maps a model-space pixel `(mx, my)` inside the active canvas back to original coordinates.
    pub fn unpad_point(self, mx: f32, my: f32, orig_w: u32, orig_h: u32) -> (f32, f32) {
        let ox = ((mx - self.pad_x as f32) / self.scale.max(1e-6)).clamp(0.0, orig_w as f32);
        let oy = ((my - self.pad_y as f32) / self.scale.max(1e-6)).clamp(0.0, orig_h as f32);
        (ox, oy)
    }
}
