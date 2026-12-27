use crate::error::Result;
use crate::model::{
    LogEntry, SecretFinding, SecretLocation, SecretRule, SecretRuleCatalog, SecretScanTextResult,
    SecretSeverity,
};
use base64::Engine as _;
use fancy_regex::Regex;
use std::collections::{BTreeMap, HashSet};
use std::path::Path;

pub const DEFAULT_MAX_BODY_SCAN_BYTES: usize = 512 * 1024;
pub const REDACTED_HEADER_PLACEHOLDER: &str = "[redacted]";

const SENSITIVE_HEADER_NAMES: &[&str] = &[
    "authorization",
    "proxy-authorization",
    "cookie",
    "set-cookie",
    "x-api-key",
    "api-key",
    "x-auth-token",
    "x-csrf-token",
    "x-xsrf-token",
];

struct CompiledSecretRule {
    rule: SecretRule,
    regex: Regex,
}

/// Scans captured HTTP traffic for secrets and redacts them before storage.
/// Never returns raw secret values in finding metadata.
pub struct SecretEngine {
    rules: Vec<SecretRule>,
    compiled: Vec<CompiledSecretRule>,
    max_body_scan_bytes: usize,
}

impl Default for SecretEngine {
    fn default() -> Self {
        Self::new(Self::default_rules(), DEFAULT_MAX_BODY_SCAN_BYTES)
    }
}

impl SecretEngine {
    pub fn new(rules: Vec<SecretRule>, max_body_scan_bytes: usize) -> Self {
        let compiled = rules
            .iter()
            .filter_map(|rule| {
                let regex = Regex::new(&rule.pattern).ok()?;
                Some(CompiledSecretRule {
                    rule: rule.clone(),
                    regex,
                })
            })
            .collect();
        Self {
            rules,
            compiled,
            max_body_scan_bytes,
        }
    }

    pub fn rules(&self) -> &[SecretRule] {
        &self.rules
    }

    pub fn max_body_scan_bytes(&self) -> usize {
        self.max_body_scan_bytes
    }

    pub fn from_json(json_str: &str, max_body_scan_bytes: usize) -> Result<Self> {
        let rules = decode_secret_rules_json(json_str)?;
        Ok(Self::new(rules, max_body_scan_bytes))
    }

    pub fn load_with_override(
        override_path: Option<&Path>,
        fallback_rules: Vec<SecretRule>,
        max_body_scan_bytes: usize,
    ) -> Self {
        if let Some(path) = override_path {
            if let Ok(contents) = std::fs::read_to_string(path) {
                if let Ok(rules) = decode_secret_rules_json(&contents) {
                    if !rules.is_empty() {
                        return Self::new(rules, max_body_scan_bytes);
                    }
                }
            }
        }
        Self::new(fallback_rules, max_body_scan_bytes)
    }

    /// Scans one text string for all configured secret rules and returns findings plus a redacted copy.
    pub fn scan_text(&self, text: &str, location: SecretLocation) -> SecretScanTextResult {
        if text.is_empty() || self.compiled.is_empty() {
            return SecretScanTextResult {
                redacted_text: text.to_string(),
                findings: Vec::new(),
            };
        }

        let mut working = text.to_string();
        let mut findings = Vec::new();
        let mut seen_ids = HashSet::new();

        for compiled in &self.compiled {
            let matches: Vec<(usize, usize, String)> = compiled
                .regex
                .find_iter(&working)
                .filter_map(|m| m.ok())
                .map(|m| (m.start(), m.end(), m.as_str().to_string()))
                .collect();

            if matches.is_empty() {
                continue;
            }

            // Record masked findings in forward order.
            for (_, _, matched_text) in &matches {
                let preview = mask_preview(matched_text);
                let finding = SecretFinding::new(
                    compiled.rule.id.clone(),
                    compiled.rule.name.clone(),
                    compiled.rule.severity,
                    location,
                    preview,
                );
                if seen_ids.insert(finding.id.clone()) {
                    findings.push(finding);
                }
            }

            // Replace matches from right to left so earlier byte offsets remain valid.
            for (start, end, matched_text) in matches.into_iter().rev() {
                let replacement = safe_replacement(&compiled.rule, &matched_text);
                working.replace_range(start..end, &replacement);
            }
        }

        SecretScanTextResult {
            redacted_text: working,
            findings,
        }
    }

    /// Scans a full LogEntry and optionally redacts sensitive headers and detected secrets.
    pub fn apply_to_log(
        &self,
        entry: &LogEntry,
        redact_secrets: bool,
        redact_headers: bool,
    ) -> LogEntry {
        let mut working = entry.clone();

        if redact_headers {
            working.request_headers = redact_headers_json(working.request_headers.as_deref());
            working.response_headers = redact_headers_json(working.response_headers.as_deref());
        }

        let mut all_findings = Vec::new();
        let mut seen_ids = HashSet::new();
        let mut append_unique = |items: Vec<SecretFinding>| {
            for item in items {
                if seen_ids.insert(item.id.clone()) {
                    all_findings.push(item);
                }
            }
        };

        let url_result = self.scan_text(&working.url, SecretLocation::Url);
        append_unique(url_result.findings);

        let query_result = working
            .query_params
            .as_deref()
            .map(|q| self.scan_text(q, SecretLocation::Url));
        if let Some(ref res) = query_result {
            append_unique(res.findings.clone());
        }

        let req_headers_result = working
            .request_headers
            .as_deref()
            .map(|h| self.scan_text(h, SecretLocation::RequestHeader));
        if let Some(ref res) = req_headers_result {
            append_unique(res.findings.clone());
        }

        let res_headers_result = working
            .response_headers
            .as_deref()
            .map(|h| self.scan_text(h, SecretLocation::ResponseHeader));
        if let Some(ref res) = res_headers_result {
            append_unique(res.findings.clone());
        }

        let req_body_result =
            self.scan_body_base64(working.request_body_base64.as_deref(), SecretLocation::RequestBody);
        if let Some((_, ref body_findings)) = req_body_result {
            append_unique(body_findings.clone());
        }

        let res_body_result =
            self.scan_body_base64(working.response_body_base64.as_deref(), SecretLocation::ResponseBody);
        if let Some((_, ref body_findings)) = res_body_result {
            append_unique(body_findings.clone());
        }

        // Preserve any findings already attached to the entry.
        append_unique(working.secret_findings.clone());

        if redact_secrets {
            working.url = url_result.redacted_text;
            if let Some(res) = query_result {
                working.query_params = Some(res.redacted_text);
            }
            if let Some(res) = req_headers_result {
                working.request_headers = Some(res.redacted_text);
            }
            if let Some(res) = res_headers_result {
                working.response_headers = Some(res.redacted_text);
            }
            if let Some((redacted_b64, _)) = req_body_result {
                working.request_body_base64 = Some(redacted_b64);
            }
            if let Some((redacted_b64, _)) = res_body_result {
                working.response_body_base64 = Some(redacted_b64);
            }
        }

        working.secret_findings_count = all_findings.len() as i64;
        working.secret_findings = all_findings;
        working
    }

    fn scan_body_base64(
        &self,
        body_b64: Option<&str>,
        location: SecretLocation,
    ) -> Option<(String, Vec<SecretFinding>)> {
        let encoded = body_b64?;
        if encoded.is_empty() {
            return None;
        }
        let bytes = base64::engine::general_purpose::STANDARD.decode(encoded).ok()?;
        if bytes.is_empty() || bytes.len() > self.max_body_scan_bytes {
            return None;
        }
        let text = String::from_utf8(bytes).ok()?;
        let result = self.scan_text(&text, location);
        if result.findings.is_empty() {
            return None;
        }
        let redacted_b64 = base64::engine::general_purpose::STANDARD.encode(result.redacted_text.as_bytes());
        Some((redacted_b64, result.findings))
    }

    /// Built-in 11 secret rules matching Resources/Rules/secret-rules.json.
    pub fn default_rules() -> Vec<SecretRule> {
        vec![
            secret_rule(
                "anthropic-api-key",
                "Anthropic API Key",
                r"sk-ant-[A-Za-z0-9_-]{20,}",
                SecretSeverity::High,
                "[redacted:anthropic-api-key]",
            ),
            secret_rule(
                "openai-api-key",
                "OpenAI API Key",
                r"sk-(?:proj-|svcacct-|live-|test-)?[A-Za-z0-9_-]{24,}",
                SecretSeverity::High,
                "[redacted:openai-api-key]",
            ),
            secret_rule(
                "xai-api-key",
                "xAI API Key",
                r"xai-[A-Za-z0-9_-]{24,}",
                SecretSeverity::High,
                "[redacted:xai-api-key]",
            ),
            secret_rule(
                "github-classic-pat",
                "GitHub Personal Access Token",
                r"gh[pousr]_[A-Za-z0-9]{36}",
                SecretSeverity::High,
                "[redacted:github-token]",
            ),
            secret_rule(
                "github-fine-grained-pat",
                "GitHub Fine-Grained Token",
                r"github_pat_[A-Za-z0-9_]{22,}",
                SecretSeverity::High,
                "[redacted:github-fine-grained-token]",
            ),
            secret_rule(
                "aws-access-key-id",
                "AWS Access Key ID",
                r"(?:AKIA|ASIA)[0-9A-Z]{16}",
                SecretSeverity::High,
                "[redacted:aws-access-key-id]",
            ),
            secret_rule(
                "slack-token",
                "Slack Token",
                r"xox[bporas]-[0-9A-Za-z-]{16,}",
                SecretSeverity::High,
                "[redacted:slack-token]",
            ),
            secret_rule(
                "bearer-jwt",
                "Bearer JWT Token",
                r"Bearer\s+eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}",
                SecretSeverity::Medium,
                "Bearer [redacted:jwt]",
            ),
            secret_rule(
                "pem-private-key",
                "Private Key Block",
                r"-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----",
                SecretSeverity::High,
                "[redacted:private-key]",
            ),
            secret_rule(
                "generic-secret-json",
                "JSON Secret Field",
                r#""(?:api_key|apiKey|client_secret|clientSecret|access_token|accessToken|refresh_token|password|secret)"\s*:\s*"(?![\[])[^"\s]{8,}""#,
                SecretSeverity::Medium,
                "[redacted:secret-field]",
            ),
            secret_rule(
                "generic-secret-form",
                "Query or Form Secret",
                r"(?:^|[?&])(?:api_key|client_secret|access_token|refresh_token|password|secret)=(?![\[])[^&\s]{8,}",
                SecretSeverity::Medium,
                "[redacted:secret-param]",
            ),
        ]
    }
}

pub fn decode_secret_rules_json(json_str: &str) -> Result<Vec<SecretRule>> {
    if let Ok(catalog) = serde_json::from_str::<SecretRuleCatalog>(json_str) {
        return Ok(catalog.rules);
    }
    let rules = serde_json::from_str::<Vec<SecretRule>>(json_str)?;
    Ok(rules)
}

/// Produces a short non-sensitive preview like "sk-a...0000" or "[redacted]".
pub fn mask_preview(raw: &str) -> String {
    let trimmed = raw.trim();
    let chars: Vec<char> = trimmed.chars().collect();
    if chars.len() < 12 {
        return "[redacted]".to_string();
    }
    let prefix: String = chars[..4].iter().collect();
    let suffix: String = chars[chars.len() - 4..].iter().collect();
    format!("{prefix}...{suffix}")
}

/// Keeps JSON and query syntax valid when replacing generic secret assignments.
fn safe_replacement(rule: &SecretRule, matched_text: &str) -> String {
    if rule.id == "generic-secret-json" {
        if let Some(colon_idx) = matched_text.find(':') {
            let key_part = &matched_text[..=colon_idx];
            return format!(r#"{key_part} "{}""#, rule.placeholder);
        }
    }
    if rule.id == "generic-secret-form" {
        if let Some(eq_idx) = matched_text.find('=') {
            let key_part = &matched_text[..=eq_idx];
            return format!("{key_part}{}", rule.placeholder);
        }
    }
    rule.placeholder.clone()
}

/// Replaces known sensitive HTTP header values with "[redacted]" in a JSON header object.
pub fn redact_headers_json(headers_json: Option<&str>) -> Option<String> {
    let raw = headers_json?;
    if raw.is_empty() {
        return Some(raw.to_string());
    }
    let parsed: serde_json::Value = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(_) => return Some(raw.to_string()),
    };
    let obj = match parsed.as_object() {
        Some(o) => o,
        None => return Some(raw.to_string()),
    };

    let mut changed = false;
    let mut sorted = BTreeMap::new();
    for (key, value) in obj {
        let lower = key.to_lowercase();
        if SENSITIVE_HEADER_NAMES.contains(&lower.as_str()) {
            sorted.insert(
                key.clone(),
                serde_json::Value::String(REDACTED_HEADER_PLACEHOLDER.to_string()),
            );
            changed = true;
        } else {
            sorted.insert(key.clone(), value.clone());
        }
    }

    if !changed {
        return Some(raw.to_string());
    }

    serde_json::to_string(&sorted).ok().or_else(|| Some(raw.to_string()))
}

fn secret_rule(
    id: &str,
    name: &str,
    pattern: &str,
    severity: SecretSeverity,
    placeholder: &str,
) -> SecretRule {
    SecretRule {
        id: id.to_string(),
        name: name.to_string(),
        pattern: pattern.to_string(),
        severity,
        placeholder: placeholder.to_string(),
        positive_examples: Vec::new(),
        negative_examples: Vec::new(),
    }
}
