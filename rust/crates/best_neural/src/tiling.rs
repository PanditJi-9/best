//! Adaptive image tiling, coordinate restoration, and cross-tile deduplication.

use serde::{Deserialize, Serialize};

use crate::detector::{DetectedRegion, PixelRect};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PageLayoutKind {
    StandardManga,
    DoubleSpread,
    TallWebtoon,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TileWindow {
    pub index: u32,
    pub x: u32,
    pub y: u32,
    pub width: u32,
    pub height: u32,
    pub visible_priority: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct TilingConfig {
    pub max_tile_height: u32,
    pub max_tile_width: u32,
    pub overlap_ratio: f32,
    pub dedup_iou_threshold: f32,
    pub contain_threshold: f32,
}

impl Default for TilingConfig {
    fn default() -> Self {
        Self {
            max_tile_height: 1600,
            max_tile_width: 1400,
            overlap_ratio: 0.25,
            dedup_iou_threshold: 0.45,
            contain_threshold: 0.78,
        }
    }
}

pub struct AdaptiveTilingEngine;

impl AdaptiveTilingEngine {
    pub fn classify(width: u32, height: u32) -> PageLayoutKind {
        if width == 0 || height == 0 {
            return PageLayoutKind::StandardManga;
        }
        let ratio = (height as f32) / (width as f32);
        if ratio > 2.2 {
            PageLayoutKind::TallWebtoon
        } else if (width as f32) > (height as f32) * 1.15 {
            PageLayoutKind::DoubleSpread
        } else {
            PageLayoutKind::StandardManga
        }
    }

    /// Generates adaptive overlapping tiles without squishing long webtoons into unreadable thumbnails.
    pub fn plan(width: u32, height: u32, config: &TilingConfig) -> Vec<TileWindow> {
        if width == 0 || height == 0 {
            return Vec::new();
        }
        let kind = Self::classify(width, height);
        let overlap = config.overlap_ratio.clamp(0.05, 0.45);

        match kind {
            PageLayoutKind::StandardManga => {
                vec![TileWindow {
                    index: 0,
                    x: 0,
                    y: 0,
                    width,
                    height,
                    visible_priority: true,
                }]
            }
            PageLayoutKind::DoubleSpread => {
                // Split wide spreads into two overlapping halves (right half prioritized first for manga).
                let half_w = ((width as f32) * (0.5 + overlap * 0.5))
                    .round()
                    .clamp(1.0, width as f32) as u32;
                let right_x = width.saturating_sub(half_w);
                vec![
                    TileWindow {
                        index: 0,
                        x: right_x,
                        y: 0,
                        width: half_w,
                        height,
                        visible_priority: true,
                    },
                    TileWindow {
                        index: 1,
                        x: 0,
                        y: 0,
                        width: half_w,
                        height,
                        visible_priority: false,
                    },
                ]
            }
            PageLayoutKind::TallWebtoon => {
                // Scale tile height relative to strip width so bubbles stay crisp.
                let target_h = ((width as f32) * 1.55)
                    .round()
                    .clamp(512.0, config.max_tile_height.max(512) as f32) as u32;
                let stride = ((target_h as f32) * (1.0 - overlap)).round().max(128.0) as u32;
                let mut tiles = Vec::new();
                let mut y = 0u32;
                let mut idx = 0u32;
                while y < height {
                    let h = target_h.min(height - y);
                    tiles.push(TileWindow {
                        index: idx,
                        x: 0,
                        y,
                        width,
                        height: h,
                        visible_priority: idx == 0,
                    });
                    if y + h >= height {
                        break;
                    }
                    y = y.saturating_add(stride);
                    idx += 1;
                }
                tiles
            }
        }
    }

    /// Translates a tile-relative detection back to full-image pixel space.
    pub fn restore_region(mut region: DetectedRegion, tile: &TileWindow) -> DetectedRegion {
        region.rect.x += tile.x as f32;
        region.rect.y += tile.y as f32;
        if let Some(poly) = &mut region.polygon {
            for pt in poly.iter_mut() {
                pt.0 += tile.x as f32;
                pt.1 += tile.y as f32;
            }
        }
        region
    }

    /// Deduplicates detections emitted across overlapping tiles without merging distinct balloons.
    pub fn deduplicate(
        mut regions: Vec<DetectedRegion>,
        config: &TilingConfig,
    ) -> Vec<DetectedRegion> {
        if regions.len() <= 1 {
            return regions;
        }
        regions.sort_by(|a, b| b.confidence.total_cmp(&a.confidence));
        let mut kept: Vec<DetectedRegion> = Vec::new();
        for cand in regions {
            let mut merged = false;
            for existing in &mut kept {
                if existing.category != cand.category {
                    continue;
                }
                let inter = existing.rect.intersection(cand.rect);
                if inter <= 0.0 {
                    continue;
                }
                let iou = existing.rect.iou(cand.rect);
                let smaller = existing.rect.area().min(cand.rect.area()).max(1e-6);
                let contain = inter / smaller;
                if iou >= config.dedup_iou_threshold || contain >= config.contain_threshold {
                    // Preserve the higher-confidence box, expanding only slightly when IoU is high.
                    if iou >= config.dedup_iou_threshold {
                        let x1 = existing.rect.x.min(cand.rect.x);
                        let y1 = existing.rect.y.min(cand.rect.y);
                        let x2 = existing.rect.x2().max(cand.rect.x2());
                        let y2 = existing.rect.y2().max(cand.rect.y2());
                        existing.rect = PixelRect {
                            x: x1,
                            y: y1,
                            w: x2 - x1,
                            h: y2 - y1,
                        };
                    }
                    merged = true;
                    break;
                }
            }
            if !merged {
                kept.push(cand);
            }
        }
        kept
    }
}
