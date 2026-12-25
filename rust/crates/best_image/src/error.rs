use thiserror::Error;

#[derive(Debug, Error)]
pub enum ImageError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("Image decode/encode error: {0}")]
    Codec(#[from] image::ImageError),

    #[error("Store error: {0}")]
    Store(#[from] best_store::StoreError),

    #[error(
        "Image exceeds maximum safe pixel budget: {width}x{height} ({megapixels:.1} MPx > 40.0 MPx)"
    )]
    ExceedsMaxMegapixels {
        width: u32,
        height: u32,
        megapixels: f64,
    },

    #[error("Image has zero width or height: {width}x{height}")]
    InvalidDimensions { width: u32, height: u32 },
}

pub type Result<T> = std::result::Result<T, ImageError>;
