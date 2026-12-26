//! Deterministic, script-aware reading order engine.
//!
//! CRITICAL: Target Arabic RTL direction NEVER reverses the source panel reading order.
//! Source layout direction (Japanese RTL manga vs Korean vertical manhwa vs Western LTR comic)
//! is tracked independently from target translation direction.

use serde::{Deserialize, Serialize};

use crate::detector::DetectedRegion;
use crate::ocr::LanguageCode;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SourceReadingDirection {
    /// Traditional Japanese manga (right-to-left columns, top-to-bottom).
    RightToLeft,
    /// Western / English comics & horizontal layouts (left-to-right, top-to-bottom).
    LeftToRight,
    /// Vertical scrolling webtoon/manhwa (strict top-to-bottom bands, LTR tie-breaker).
    VerticalScroll,
}

impl SourceReadingDirection {
    pub fn default_for_source(lang: LanguageCode, is_tall_webtoon: bool) -> Self {
        if is_tall_webtoon {
            return Self::VerticalScroll;
        }
        match lang {
            LanguageCode::Ja => Self::RightToLeft,
            LanguageCode::Ko => Self::VerticalScroll,
            LanguageCode::Zh => Self::RightToLeft,
            LanguageCode::Ar => Self::RightToLeft,
            LanguageCode::En | LanguageCode::Unknown => Self::LeftToRight,
        }
    }
}

pub struct ReadingOrderEngine;

impl ReadingOrderEngine {
    /// Sorts detected regions deterministically and writes sequential `reading_order` indices.
    pub fn sort_regions(regions: &mut [DetectedRegion], direction: SourceReadingDirection) {
        if regions.is_empty() {
            return;
        }
        if regions.len() == 1 {
            regions[0].reading_order = Some(0);
            return;
        }

        let mut heights: Vec<f32> = regions.iter().map(|r| r.rect.h.max(1.0)).collect();
        heights.sort_by(f32::total_cmp);
        let median_h = heights[heights.len() / 2];

        // Vertical scroll uses tighter row bands so stacked manhwa dialogue reads strictly top->bottom.
        let band_tolerance = match direction {
            SourceReadingDirection::VerticalScroll => median_h * 0.45,
            SourceReadingDirection::RightToLeft | SourceReadingDirection::LeftToRight => {
                median_h * 0.75
            }
        };

        regions.sort_by(|a, b| {
            let (acx, acy) = a.rect.center();
            let (bcx, bcy) = b.rect.center();
            let dy = acy - bcy;
            if dy.abs() > band_tolerance {
                return acy.total_cmp(&bcy);
            }
            match direction {
                SourceReadingDirection::RightToLeft => bcx.total_cmp(&acx),
                SourceReadingDirection::LeftToRight | SourceReadingDirection::VerticalScroll => {
                    acx.total_cmp(&bcx)
                }
            }
        });

        for (idx, region) in regions.iter_mut().enumerate() {
            region.reading_order = Some(idx as u32);
        }
    }
}
