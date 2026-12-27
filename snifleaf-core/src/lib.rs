pub mod category;
pub mod error;
pub mod ffi;
pub mod model;
pub mod secrets;
pub mod storage;

pub const CORE_VERSION: &str = env!("CARGO_PKG_VERSION");
