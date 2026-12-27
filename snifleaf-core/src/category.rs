use crate::error::Result;
use crate::model::{CategoryRule, CategoryRuleCatalog, LogEntry, TrafficCategory};
use std::path::Path;

/// Data-driven URL and response categorization engine.
/// Evaluates rules in order and returns the first matching TrafficCategory.
#[derive(Debug, Clone)]
pub struct CategoryEngine {
    rules: Vec<CategoryRule>,
}

impl Default for CategoryEngine {
    fn default() -> Self {
        Self::new(Self::default_rules())
    }
}

impl CategoryEngine {
    pub fn new(rules: Vec<CategoryRule>) -> Self {
        Self { rules }
    }

    pub fn rules(&self) -> &[CategoryRule] {
        &self.rules
    }

    /// Parses rules from either a catalog object `{ "version": 1, "rules": [...] }`
    /// or a plain JSON array of rules.
    pub fn from_json(json_str: &str) -> Result<Self> {
        let rules = decode_rules_json(json_str)?;
        Ok(Self::new(rules))
    }

    /// Loads rules from a user override file if present, valid, and non-empty;
    /// otherwise falls back to the provided default rules.
    pub fn load_with_override(override_path: Option<&Path>, fallback_rules: Vec<CategoryRule>) -> Self {
        if let Some(path) = override_path {
            if let Ok(contents) = std::fs::read_to_string(path) {
                if let Ok(rules) = decode_rules_json(&contents) {
                    if !rules.is_empty() {
                        return Self::new(rules);
                    }
                }
            }
        }
        Self::new(fallback_rules)
    }

    /// Categorizes a LogEntry by inspecting its method, host, path, URL, and response Content-Type header.
    pub fn categorize(&self, entry: &LogEntry) -> TrafficCategory {
        let content_type = extract_content_type(entry.response_headers.as_deref());
        self.categorize_fields(
            &entry.method,
            &entry.url,
            entry.host.as_deref(),
            entry.path.as_deref(),
            content_type.as_deref(),
        )
    }

    /// Categorizes raw request fields without requiring a full LogEntry.
    pub fn categorize_fields(
        &self,
        method: &str,
        url: &str,
        host: Option<&str>,
        path: Option<&str>,
        response_content_type: Option<&str>,
    ) -> TrafficCategory {
        for rule in &self.rules {
            if rule_matches(rule, method, url, host, path, response_content_type) {
                return rule.category;
            }
        }
        TrafficCategory::Others
    }

    /// Built-in default rules matching Resources/Rules/category-rules.json.
    pub fn default_rules() -> Vec<CategoryRule> {
        vec![
            rule_path("GraphQL endpoint", "/graphql", TrafficCategory::GraphQL),
            rule_path("OAuth endpoint", "/oauth", TrafficCategory::Auth),
            rule_path("Login endpoint", "/login", TrafficCategory::Auth),
            rule_path("Auth path", "/auth", TrafficCategory::Auth),
            rule_path("Token endpoint", "/token", TrafficCategory::Auth),
            rule_path("WebSocket path", "/socket", TrafficCategory::WebSocket),
            rule_url("WebSocket URL", "ws://", TrafficCategory::WebSocket),
            rule_url("Secure WebSocket URL", "wss://", TrafficCategory::WebSocket),
            rule_url("Video path", "video", TrafficCategory::VideoStreaming),
            rule_ct("Video content type", "video/", TrafficCategory::VideoStreaming),
            rule_ct("Audio content type", "audio/", TrafficCategory::Media),
            rule_ct("Image content type", "image/", TrafficCategory::Media),
            rule_host("Analytics host", "analytics", TrafficCategory::Analytics),
            rule_path("Telemetry path", "/telemetry", TrafficCategory::Analytics),
            rule_path("Metrics path", "/metrics", TrafficCategory::Analytics),
            rule_path("Static assets", "/static/", TrafficCategory::StaticAsset),
            rule_path("Assets path", "/assets/", TrafficCategory::StaticAsset),
            rule_url("Email IMAP", "imap", TrafficCategory::Email),
            rule_url("Calendar CalDAV", "caldav", TrafficCategory::Calendars),
            rule_url("Chat service", "chime", TrafficCategory::CallChat),
            rule_url("News", "news", TrafficCategory::NewsAndInformation),
            rule_ct("JSON API", "application/json", TrafficCategory::Api),
            rule_path("API path", "/api/", TrafficCategory::Api),
            rule_host("API host", "api.", TrafficCategory::Api),
        ]
    }
}

pub fn decode_rules_json(json_str: &str) -> Result<Vec<CategoryRule>> {
    if let Ok(catalog) = serde_json::from_str::<CategoryRuleCatalog>(json_str) {
        return Ok(catalog.rules);
    }
    let rules = serde_json::from_str::<Vec<CategoryRule>>(json_str)?;
    Ok(rules)
}

fn rule_matches(
    rule: &CategoryRule,
    method: &str,
    url: &str,
    host: Option<&str>,
    path: Option<&str>,
    response_content_type: Option<&str>,
) -> bool {
    if let Some(method_filter) = rule.method.as_deref() {
        if !method.eq_ignore_ascii_case(method_filter) {
            return false;
        }
    }
    if let Some(host_part) = rule.host_contains.as_deref() {
        let host_lower = host.unwrap_or("").to_lowercase();
        if !host_lower.contains(&host_part.to_lowercase()) {
            return false;
        }
    }
    if let Some(path_part) = rule.path_contains.as_deref() {
        let path_lower = path.unwrap_or("").to_lowercase();
        if !path_lower.contains(&path_part.to_lowercase()) {
            return false;
        }
    }
    if let Some(url_part) = rule.url_contains.as_deref() {
        if !url.to_lowercase().contains(&url_part.to_lowercase()) {
            return false;
        }
    }
    if let Some(ct_part) = rule.content_type_contains.as_deref() {
        let ct_lower = response_content_type.unwrap_or("").to_lowercase();
        if !ct_lower.contains(&ct_part.to_lowercase()) {
            return false;
        }
    }
    true
}

/// Extracts the response Content-Type header value from a JSON headers object.
pub fn extract_content_type(headers_json: Option<&str>) -> Option<String> {
    let raw = headers_json?;
    if raw.is_empty() {
        return None;
    }
    let value: serde_json::Value = serde_json::from_str(raw).ok()?;
    let obj = value.as_object()?;
    for (key, val) in obj {
        if key.eq_ignore_ascii_case("content-type") {
            if let Some(s) = val.as_str() {
                return Some(s.to_string());
            }
        }
    }
    None
}

fn rule_path(name: &str, path: &str, category: TrafficCategory) -> CategoryRule {
    CategoryRule {
        name: name.to_string(),
        host_contains: None,
        path_contains: Some(path.to_string()),
        url_contains: None,
        method: None,
        content_type_contains: None,
        category,
    }
}

fn rule_host(name: &str, host: &str, category: TrafficCategory) -> CategoryRule {
    CategoryRule {
        name: name.to_string(),
        host_contains: Some(host.to_string()),
        path_contains: None,
        url_contains: None,
        method: None,
        content_type_contains: None,
        category,
    }
}

fn rule_url(name: &str, url: &str, category: TrafficCategory) -> CategoryRule {
    CategoryRule {
        name: name.to_string(),
        host_contains: None,
        path_contains: None,
        url_contains: Some(url.to_string()),
        method: None,
        content_type_contains: None,
        category,
    }
}

fn rule_ct(name: &str, ct: &str, category: TrafficCategory) -> CategoryRule {
    CategoryRule {
        name: name.to_string(),
        host_contains: None,
        path_contains: None,
        url_contains: None,
        method: None,
        content_type_contains: Some(ct.to_string()),
        category,
    }
}
