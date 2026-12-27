use thiserror::Error;

#[derive(Debug, Error)]
pub enum SnifLeafError {
    #[error("SQLite error: {0}")]
    Sqlite(#[from] rusqlite::Error),

    #[error("JSON error: {0}")]
    Json(#[from] serde_json::Error),

    #[error("Regex error: {0}")]
    Regex(#[from] fancy_regex::Error),

    #[error("IO error: {0}")]
    Io(#[from] std::io::Error),

    #[error("Invalid input: {0}")]
    InvalidInput(String),

    #[error("Internal lock poisoned")]
    LockPoisoned,
}

pub type Result<T> = std::result::Result<T, SnifLeafError>;
