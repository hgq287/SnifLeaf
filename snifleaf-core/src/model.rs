use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// Traffic category assigned to an HTTP exchange.
/// Wire values match Swift `TrafficCategory.rawValue` exactly.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TrafficCategory {
    #[serde(rename = "Unknown")]
    Unknown,
    #[serde(rename = "Others")]
    Others,
    #[serde(rename = "API")]
    Api,
    #[serde(rename = "Auth")]
    Auth,
    #[serde(rename = "GraphQL")]
    GraphQL,
    #[serde(rename = "Analytics")]
    Analytics,
    #[serde(rename = "Media")]
    Media,
    #[serde(rename = "Static")]
    StaticAsset,
    #[serde(rename = "WebSocket")]
    WebSocket,
    #[serde(rename = "Video Streaming")]
    VideoStreaming,
    #[serde(rename = "Email")]
    Email,
    #[serde(rename = "Calendars")]
    Calendars,
    #[serde(rename = "Call/Chat")]
    CallChat,
    #[serde(rename = "News & Information")]
    NewsAndInformation,
    #[serde(rename = "Social Media")]
    SocialMedia,
    #[serde(rename = "Shopping")]
    Shopping,
    #[serde(rename = "Productivity")]
    Productivity,
    #[serde(rename = "Security/VPN")]
    Security,
    #[serde(rename = "File Transfer")]
    FileTransfer,
    #[serde(rename = "Google Services")]
    GoogleServices,
    #[serde(rename = "Gaming")]
    Gaming,
    #[serde(rename = "System Updates")]
    SystemUpdates,
    #[serde(rename = "Advertisement")]
    Advertisement,
    #[serde(rename = "IoT Device")]
    IoTDevice,
    #[serde(rename = "Peer-to-Peer")]
    P2P,
}

impl Default for TrafficCategory {
    fn default() -> Self {
        Self::Unknown
    }
}

impl TrafficCategory {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Unknown => "Unknown",
            Self::Others => "Others",
            Self::Api => "API",
            Self::Auth => "Auth",
            Self::GraphQL => "GraphQL",
            Self::Analytics => "Analytics",
            Self::Media => "Media",
            Self::StaticAsset => "Static",
            Self::WebSocket => "WebSocket",
            Self::VideoStreaming => "Video Streaming",
            Self::Email => "Email",
            Self::Calendars => "Calendars",
            Self::CallChat => "Call/Chat",
            Self::NewsAndInformation => "News & Information",
            Self::SocialMedia => "Social Media",
            Self::Shopping => "Shopping",
            Self::Productivity => "Productivity",
            Self::Security => "Security/VPN",
            Self::FileTransfer => "File Transfer",
            Self::GoogleServices => "Google Services",
            Self::Gaming => "Gaming",
            Self::SystemUpdates => "System Updates",
            Self::Advertisement => "Advertisement",
            Self::IoTDevice => "IoT Device",
            Self::P2P => "Peer-to-Peer",
        }
    }

    /// Parses a stored category string with backward compatibility for older names.
    pub fn from_str_compat(value: &str) -> Self {
        match value {
            "Unknown" => Self::Unknown,
            "Others" => Self::Others,
            "API" | "API Call (JSON)" => Self::Api,
            "Auth" => Self::Auth,
            "GraphQL" => Self::GraphQL,
            "Analytics" => Self::Analytics,
            "Media" => Self::Media,
            "Static" => Self::StaticAsset,
            "WebSocket" | "Socket" => Self::WebSocket,
            "Video Streaming" => Self::VideoStreaming,
            "Email" => Self::Email,
            "Calendars" => Self::Calendars,
            "Call/Chat" => Self::CallChat,
            "News & Information" => Self::NewsAndInformation,
            "Social Media" => Self::SocialMedia,
            "Shopping" => Self::Shopping,
            "Productivity" => Self::Productivity,
            "Security/VPN" => Self::Security,
            "File Transfer" => Self::FileTransfer,
            "Google Services" => Self::GoogleServices,
            "Gaming" => Self::Gaming,
            "System Updates" => Self::SystemUpdates,
            "Advertisement" => Self::Advertisement,
            "IoT Device" => Self::IoTDevice,
            "Peer-to-Peer" => Self::P2P,
            "Flo Web" | "Flo App" | "Flo Agile Orders" | "Sorts Endpoints" => Self::Others,
            _ => Self::Unknown,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SecretSeverity {
    High,
    Medium,
    Low,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SecretLocation {
    Url,
    RequestHeader,
    RequestBody,
    ResponseHeader,
    ResponseBody,
}

impl SecretLocation {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Url => "url",
            Self::RequestHeader => "requestHeader",
            Self::RequestBody => "requestBody",
            Self::ResponseHeader => "responseHeader",
            Self::ResponseBody => "responseBody",
        }
    }
}

/// Metadata for a possible secret detected in a captured exchange.
/// Only masked previews are stored here, never raw secret values.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SecretFinding {
    pub id: String,
    pub rule_id: String,
    pub rule_name: String,
    pub severity: SecretSeverity,
    pub location: SecretLocation,
    pub masked_preview: String,
}

impl SecretFinding {
    pub fn new(
        rule_id: impl Into<String>,
        rule_name: impl Into<String>,
        severity: SecretSeverity,
        location: SecretLocation,
        masked_preview: impl Into<String>,
    ) -> Self {
        let rule_id = rule_id.into();
        let masked_preview = masked_preview.into();
        let id = format!("{}:{}:{}", rule_id, location.as_str(), masked_preview);
        Self {
            id,
            rule_id,
            rule_name: rule_name.into(),
            severity,
            location,
            masked_preview,
        }
    }
}

/// Canonical captured HTTP exchange model shared across all clients.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogEntry {
    #[serde(default)]
    pub id: Option<i64>,
    /// UTC timestamp in milliseconds since Unix epoch.
    pub timestamp_ms: i64,
    pub method: String,
    pub url: String,
    #[serde(default)]
    pub host: Option<String>,
    #[serde(default)]
    pub path: Option<String>,
    #[serde(default)]
    pub query_params: Option<String>,
    pub request_size: i64,
    pub response_size: i64,
    pub status_code: i64,
    pub latency: f64,
    #[serde(default)]
    pub request_headers: Option<String>,
    #[serde(default)]
    pub response_headers: Option<String>,
    /// Lossless base64-encoded request body bytes.
    #[serde(default)]
    pub request_body_base64: Option<String>,
    /// Lossless base64-encoded response body bytes.
    #[serde(default)]
    pub response_body_base64: Option<String>,
    #[serde(default)]
    pub traffic_category: TrafficCategory,
    #[serde(default)]
    pub process_name: Option<String>,
    #[serde(default)]
    pub process_id: Option<i64>,
    #[serde(default)]
    pub secret_findings_count: i64,
    #[serde(default)]
    pub secret_findings: Vec<SecretFinding>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CategoryRuleCatalog {
    #[serde(default = "default_version")]
    pub version: u32,
    pub rules: Vec<CategoryRule>,
}

fn default_version() -> u32 {
    1
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CategoryRule {
    pub name: String,
    #[serde(default)]
    pub host_contains: Option<String>,
    #[serde(default)]
    pub path_contains: Option<String>,
    #[serde(default)]
    pub url_contains: Option<String>,
    #[serde(default)]
    pub method: Option<String>,
    #[serde(default)]
    pub content_type_contains: Option<String>,
    pub category: TrafficCategory,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SecretRuleCatalog {
    #[serde(default = "default_version")]
    pub version: u32,
    pub rules: Vec<SecretRule>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SecretRule {
    pub id: String,
    pub name: String,
    pub pattern: String,
    pub severity: SecretSeverity,
    pub placeholder: String,
    #[serde(default)]
    pub positive_examples: Vec<String>,
    #[serde(default)]
    pub negative_examples: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SecretScanTextResult {
    pub redacted_text: String,
    pub findings: Vec<SecretFinding>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LogMethodFilter {
    #[serde(rename = "GET")]
    Get,
    #[serde(rename = "POST")]
    Post,
    #[serde(rename = "PUT")]
    Put,
    #[serde(rename = "PATCH")]
    Patch,
    #[serde(rename = "DELETE")]
    Delete,
    #[serde(rename = "OTHER")]
    Other,
}

impl LogMethodFilter {
    pub const NAMED_METHODS: [&'static str; 5] = ["GET", "POST", "PUT", "PATCH", "DELETE"];

    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Get => "GET",
            Self::Post => "POST",
            Self::Put => "PUT",
            Self::Patch => "PATCH",
            Self::Delete => "DELETE",
            Self::Other => "OTHER",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(try_from = "i64", into = "i64")]
pub enum LogStatusClass {
    Success = 2,
    Redirect = 3,
    ClientError = 4,
    ServerError = 5,
}

impl From<LogStatusClass> for i64 {
    fn from(value: LogStatusClass) -> Self {
        value as i64
    }
}

impl TryFrom<i64> for LogStatusClass {
    type Error = String;

    fn try_from(value: i64) -> Result<Self, Self::Error> {
        match value {
            2 => Ok(Self::Success),
            3 => Ok(Self::Redirect),
            4 => Ok(Self::ClientError),
            5 => Ok(Self::ServerError),
            _ => Err(format!("Unsupported status class: {value}")),
        }
    }
}

impl LogStatusClass {
    pub fn lower_bound(&self) -> i64 {
        (*self as i64) * 100
    }

    pub fn upper_bound(&self) -> i64 {
        ((*self as i64) + 1) * 100
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogQueryFilter {
    #[serde(default)]
    pub methods: Vec<LogMethodFilter>,
    #[serde(default)]
    pub status_classes: Vec<LogStatusClass>,
    #[serde(default)]
    pub process_name: Option<String>,
    #[serde(default)]
    pub category: Option<TrafficCategory>,
    #[serde(default)]
    pub has_secrets: bool,
    #[serde(default)]
    pub search_bodies: bool,
}

impl LogQueryFilter {
    pub fn normalized_process_name(&self) -> Option<&str> {
        self.process_name
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum LogSortKey {
    Time,
    Method,
    Status,
    ProcessName,
    Host,
    Path,
    Latency,
    RequestSize,
    ResponseSize,
}

impl Default for LogSortKey {
    fn default() -> Self {
        Self::Time
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogSortOrder {
    #[serde(default)]
    pub key: LogSortKey,
    #[serde(default)]
    pub ascending: bool,
}

impl Default for LogSortOrder {
    fn default() -> Self {
        Self {
            key: LogSortKey::Time,
            ascending: false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogPageCursor {
    pub timestamp_ms: i64,
    pub id: i64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogQueryRequest {
    #[serde(default = "default_limit")]
    pub limit: i64,
    #[serde(default)]
    pub offset: i64,
    #[serde(default)]
    pub cursor: Option<LogPageCursor>,
    #[serde(default)]
    pub search_text: String,
    #[serde(default)]
    pub host: Option<String>,
    #[serde(default)]
    pub filter: LogQueryFilter,
    #[serde(default)]
    pub sort: LogSortOrder,
}

fn default_limit() -> i64 {
    100
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogPage {
    pub items: Vec<LogEntry>,
    pub next_cursor: Option<LogPageCursor>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogSummary {
    pub total_count: i64,
    pub success_count: i64,
    pub redirect_count: i64,
    pub client_error_count: i64,
    pub server_error_count: i64,
    pub average_latency: f64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostLogCount {
    pub host: String,
    pub count: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessLogCount {
    pub process_name: String,
    pub count: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RetentionPolicy {
    pub max_age_days: i64,
    pub max_row_count: i64,
    #[serde(default)]
    pub now_ms: Option<i64>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StoreStats {
    pub total_rows: i64,
    pub distinct_hosts: i64,
    pub distinct_processes: i64,
    pub rows_with_secrets: i64,
    pub category_counts: BTreeMap<String, i64>,
}

/// Local-only unredacted copy of a log entry when "keep originals" is explicitly enabled.
/// Never returned by normal list queries or included in standard exports.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogEntryOriginal {
    pub log_entry_id: i64,
    pub url: String,
    #[serde(default)]
    pub request_headers: Option<String>,
    #[serde(default)]
    pub response_headers: Option<String>,
    #[serde(default)]
    pub request_body_base64: Option<String>,
    #[serde(default)]
    pub response_body_base64: Option<String>,
    pub saved_at_ms: i64,
}
