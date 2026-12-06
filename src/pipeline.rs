#![allow(dead_code)] // Contracts for the Windows prototype adapters.

pub struct Frame {
    pub width: u32,
    pub height: u32,
    pub stride: usize,
    pub bgra: Vec<u8>,
}

pub struct Region {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

pub type StageResult<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

pub trait Capture {
    fn next_region(&mut self, region: &Region) -> StageResult<Option<Frame>>;
}

pub trait Ocr {
    fn recognize_english(&mut self, frame: &Frame) -> StageResult<String>;
}

pub trait Translator {
    fn translate_to_thai(&mut self, source: &str) -> StageResult<String>;
}

pub trait Overlay {
    fn show(&mut self, translation: &str) -> StageResult<()>;
    fn clear(&mut self);
}
