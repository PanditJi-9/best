pub mod error;
pub mod probe;
pub mod slicer;

use std::path::Path;

use best_store::{AssetKind, NewAsset, Store};

pub use error::{ImageError, Result};
pub use probe::{
    enforce_pixel_guard, probe_adaptive_mode, probe_dimensions, AdaptiveReadingMode,
    ProbedDimensions, MAX_PIXELS,
};
pub use slicer::{
    find_gutter_cuts, normalize_to_srgb, sha256_hex, slice_image_to_disk, SlicedTile,
    DEFAULT_MAX_TILE_HEIGHT,
};

/// Result of ingesting a page through the 40 MPx guard, sRGB normalize, and seam-slicer.
#[derive(Debug, Clone)]
pub struct IngestedPage {
    pub asset_sha256: String,
    pub dims: ProbedDimensions,
    pub is_webtoon_strip: bool,
    pub tiles: Vec<SlicedTile>,
}

/// Opens a local image, enforces the 40 MPx header-only guard, registers it in `best_store`,
/// and produces GPU-safe blank-gutter slices inside `cache_dir`.
pub fn ingest_and_slice_page(
    path: &Path,
    cache_dir: &Path,
    store: Option<&Store>,
    max_tile_height: u32,
) -> Result<IngestedPage> {
    let dims = probe_dimensions(path)?;
    let raw_bytes = std::fs::read(path)?;
    let hash = sha256_hex(&raw_bytes);

    let decoded = image::load_from_memory(&raw_bytes)?;
    let rgba = normalize_to_srgb(&decoded);
    let tiles = slice_image_to_disk(&rgba, &hash, cache_dir, max_tile_height)?;

    if let Some(st) = store {
        let _ = st.assets().register_asset(&NewAsset {
            sha256: &hash,
            kind: AssetKind::Page,
            rel_path: &path.to_string_lossy(),
            mime_type: "image/png",
            byte_size: raw_bytes.len() as i64,
            width: Some(dims.width),
            height: Some(dims.height),
            pinned_by_download: false,
            expires_at: None,
        })?;
    }

    Ok(IngestedPage {
        asset_sha256: hash,
        dims,
        is_webtoon_strip: dims.is_webtoon_strip() || tiles.len() > 1,
        tiles,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{ImageFormat, Rgba, RgbaImage};

    #[test]
    fn enforces_40_megapixel_guard_without_allocating() {
        assert!(enforce_pixel_guard(4000, 10_000).is_ok()); // Exactly 40 MPx
        let err = enforce_pixel_guard(5000, 10_000).expect_err("50 MPx must be rejected");
        assert!(matches!(err, ImageError::ExceedsMaxMegapixels { .. }));
        assert!(enforce_pixel_guard(0, 100).is_err());
    }

    #[test]
    fn seam_slicer_cuts_on_blank_panel_gutter() {
        // 120 x 1400 synthetic strip: noisy panel artwork except a pure white gutter at y=580..620
        let mut img = RgbaImage::new(120, 1400);
        for y in 0..1400 {
            let is_gutter = (580..=620).contains(&y) || (1160..=1190).contains(&y);
            for x in 0..120 {
                let pixel = if is_gutter {
                    Rgba([255, 255, 255, 255])
                } else {
                    let v = ((x * 37 + y * 13) % 255) as u8;
                    Rgba([v, 255 - v, (v / 2), 255])
                };
                img.put_pixel(x, y, pixel);
            }
        }

        let cuts = find_gutter_cuts(&img, 650);
        assert!(cuts.len() >= 3, "expected at least 2 slices, got {cuts:?}");
        // First internal cut must land inside the blank gutter [580, 620]
        assert!(
            (580..=620).contains(&cuts[1]),
            "expected gutter cut near 580..=620, got {}",
            cuts[1]
        );
    }

    #[test]
    fn adaptive_mode_prober_distinguishes_webtoon_and_paged() {
        let webtoon = vec![
            ProbedDimensions {
                width: 800,
                height: 1200,
            }, // cover skipped
            ProbedDimensions {
                width: 800,
                height: 3000,
            },
            ProbedDimensions {
                width: 800,
                height: 2800,
            },
            ProbedDimensions {
                width: 800,
                height: 3200,
            },
            ProbedDimensions {
                width: 800,
                height: 2600,
            },
        ];
        assert_eq!(
            probe_adaptive_mode(&webtoon),
            AdaptiveReadingMode::ContinuousTtb
        );

        let shallow_slices = vec![
            ProbedDimensions {
                width: 800,
                height: 1200,
            },
            ProbedDimensions {
                width: 800,
                height: 300,
            },
            ProbedDimensions {
                width: 800,
                height: 280,
            },
            ProbedDimensions {
                width: 790,
                height: 310,
            },
        ];
        assert_eq!(
            probe_adaptive_mode(&shallow_slices),
            AdaptiveReadingMode::ContinuousTtb
        );

        let manga = vec![
            ProbedDimensions {
                width: 1000,
                height: 1400,
            },
            ProbedDimensions {
                width: 1000,
                height: 1410,
            },
            ProbedDimensions {
                width: 1000,
                height: 1400,
            },
            ProbedDimensions {
                width: 1000,
                height: 1420,
            },
        ];
        assert_eq!(probe_adaptive_mode(&manga), AdaptiveReadingMode::Paged);
    }

    #[test]
    fn ingests_and_slices_image_into_disk_tiles_and_store() {
        let dir = tempfile::tempdir().expect("tempdir");
        let img_path = dir.path().join("strip.png");
        let cache_dir = dir.path().join("cache");

        let mut img = RgbaImage::from_pixel(64, 500, Rgba([240, 240, 240, 255]));
        for y in 100..150 {
            for x in 0..64 {
                img.put_pixel(x, y, Rgba([20, 40, 200, 255]));
            }
        }
        img.save_with_format(&img_path, ImageFormat::Png)
            .expect("save png");

        let store = Store::open_in_memory().expect("open store");
        let ingested =
            ingest_and_slice_page(&img_path, &cache_dir, Some(&store), 256).expect("ingest");

        assert_eq!(ingested.dims.width, 64);
        assert_eq!(ingested.dims.height, 500);
        assert!(ingested.tiles.len() >= 2);
        for t in &ingested.tiles {
            assert!(t.tile_path.is_file());
        }

        let reg = store
            .assets()
            .get_asset(&ingested.asset_sha256)
            .expect("query asset")
            .expect("asset exists");
        assert_eq!(reg.byte_size, std::fs::metadata(&img_path).unwrap().len() as i64);
    }
}
