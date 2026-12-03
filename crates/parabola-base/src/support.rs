//! Pure-FOSS voluntary sponsorship and community link metadata for PARABOLA.

use serde::{Deserialize, Serialize};

pub const PATREON_URL: &str = "https://patreon.com/departmentoftheunseen";
pub const KOFI_URL: &str = "https://ko-fi.com/departmentoftheunseen";
pub const STRIKE_URL: &str = "https://strike.me/@pumpkinhead";
pub const CASHAPP_HANDLE: &str = "$horrorpunkwizard";
pub const CASHAPP_URL: &str = "https://cash.app/$horrorpunkwizard";
pub const X_SOCIAL_HANDLE: &str = "@deptoftheunseen";
pub const X_SOCIAL_URL: &str = "https://x.com/deptoftheunseen";
pub const DEFAULT_DONATE_URL: &str = PATREON_URL;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SupportLinkOption {
    pub id: String,
    pub label: String,
    pub kind: String, // "sponsor" | "social"
    pub handle: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub coming_soon: bool,
}

fn valid_http_env(name: &str) -> Option<String> {
    std::env::var(name).ok().and_then(|v| {
        let trimmed = v.trim();
        (trimmed.starts_with("https://") || trimmed.starts_with("http://"))
            .then(|| trimmed.to_string())
    })
}

pub fn default_donate_url() -> String {
    valid_http_env("PARABOLA_DONATE_URL").unwrap_or_else(|| DEFAULT_DONATE_URL.to_string())
}

pub fn default_support_links() -> Vec<SupportLinkOption> {
    let gh_sponsors = valid_http_env("PARABOLA_GITHUB_SPONSORS_URL");
    vec![
        SupportLinkOption {
            id: "patreon".to_string(),
            label: "Patreon".to_string(),
            kind: "sponsor".to_string(),
            handle: "patreon.com/departmentoftheunseen".to_string(),
            url: Some(PATREON_URL.to_string()),
            coming_soon: false,
        },
        SupportLinkOption {
            id: "kofi".to_string(),
            label: "Ko-fi".to_string(),
            kind: "sponsor".to_string(),
            handle: "ko-fi.com/departmentoftheunseen".to_string(),
            url: Some(KOFI_URL.to_string()),
            coming_soon: false,
        },
        SupportLinkOption {
            id: "strike".to_string(),
            label: "Strike".to_string(),
            kind: "sponsor".to_string(),
            handle: "strike.me/@pumpkinhead".to_string(),
            url: Some(STRIKE_URL.to_string()),
            coming_soon: false,
        },
        SupportLinkOption {
            id: "cashapp".to_string(),
            label: "Cash App".to_string(),
            kind: "sponsor".to_string(),
            handle: CASHAPP_HANDLE.to_string(),
            url: Some(CASHAPP_URL.to_string()),
            coming_soon: false,
        },
        SupportLinkOption {
            id: "github_sponsors".to_string(),
            label: "GitHub Sponsors".to_string(),
            kind: "sponsor".to_string(),
            handle: if gh_sponsors.is_some() {
                "GitHub Sponsors".to_string()
            } else {
                "Link to come".to_string()
            },
            coming_soon: gh_sponsors.is_none(),
            url: gh_sponsors,
        },
        SupportLinkOption {
            id: "x_social".to_string(),
            label: "X".to_string(),
            kind: "social".to_string(),
            handle: X_SOCIAL_HANDLE.to_string(),
            url: Some(X_SOCIAL_URL.to_string()),
            coming_soon: false,
        },
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn support_links_include_all_pure_foss_channels() {
        let links = default_support_links();
        assert!(links.len() >= 6);
        assert!(links.iter().any(|l| l.id == "patreon" && l.url.as_deref() == Some(PATREON_URL)));
        assert!(links.iter().any(|l| l.id == "cashapp" && l.handle == CASHAPP_HANDLE));
        assert!(links.iter().any(|l| l.id == "x_social" && l.handle == X_SOCIAL_HANDLE));
    }
}
