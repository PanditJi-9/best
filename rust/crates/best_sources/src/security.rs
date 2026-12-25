use std::net::IpAddr;

use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use url::Url;

use crate::error::{Result, SourceError};

/// Hard sandbox memory cap per Wasm/declarative connector (16 MiB).
pub const SANDBOX_MAX_MEMORY_BYTES: usize = 16 * 1024 * 1024;

/// Returns true only for loopback / RFC-1918 LAN addresses allowed to use cleartext HTTP.
pub fn is_lan_or_loopback_host(host: &str) -> bool {
    let clean = host.trim_matches(['[', ']']);
    if clean.eq_ignore_ascii_case("localhost") || clean.ends_with(".local") {
        return true;
    }
    if let Ok(ip) = clean.parse::<IpAddr>() {
        return match ip {
            IpAddr::V4(v4) => v4.is_loopback() || v4.is_private() || v4.is_link_local(),
            IpAddr::V6(v6) => v6.is_loopback(),
        };
    }
    false
}

/// Strictly validates every outbound request URL before any socket opens:
/// - Globally HTTPS-only (cleartext allowed ONLY for explicit LAN/localhost hosts).
/// - Host MUST match the connector's declared `allowed_domains`.
pub fn check_outbound_url(raw_url: &str, allowed_domains: &[String]) -> Result<Url> {
    let parsed = Url::parse(raw_url).map_err(|e| SourceError::InvalidUrl(raw_url.into(), e.to_string()))?;
    let host = parsed
        .host_str()
        .ok_or_else(|| SourceError::InvalidUrl(raw_url.into(), "missing host".into()))?;

    match parsed.scheme() {
        "https" => {}
        "http" if is_lan_or_loopback_host(host) => {}
        "http" => return Err(SourceError::CleartextBlocked(host.to_string())),
        other => {
            return Err(SourceError::InvalidUrl(
                raw_url.into(),
                format!("unsupported scheme `{other}`"),
            ))
        }
    }

    let allowed = allowed_domains.iter().any(|d| {
        let domain = d.to_ascii_lowercase();
        let h = host.to_ascii_lowercase();
        h == domain || h.ends_with(&format!(".{domain}"))
    });

    if !allowed {
        return Err(SourceError::DomainNotAllowed {
            host: host.to_string(),
        });
    }

    Ok(parsed)
}

/// Signed declarative / Wasm connector manifest metadata.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ConnectorManifest {
    pub id: String,
    pub name: String,
    pub version: String,
    pub allowed_domains: Vec<String>,
    pub memory_limit_bytes: usize,
    pub update_mode: String,
}

/// Verifies an Ed25519 signature over canonical manifest bytes and returns the key fingerprint.
pub fn verify_connector_signature(
    manifest: &ConnectorManifest,
    public_key_bytes: &[u8; 32],
    signature_bytes: &[u8; 64],
) -> Result<String> {
    if manifest.memory_limit_bytes > SANDBOX_MAX_MEMORY_BYTES {
        return Err(SourceError::SandboxMemoryExceeded {
            requested_bytes: manifest.memory_limit_bytes,
            limit_bytes: SANDBOX_MAX_MEMORY_BYTES,
        });
    }

    let key = VerifyingKey::from_bytes(public_key_bytes).map_err(|_| SourceError::InvalidSignature)?;
    let sig = Signature::from_bytes(signature_bytes);
    let canonical = serde_json::to_vec(manifest)?;
    key.verify(&canonical, &sig)
        .map_err(|_| SourceError::InvalidSignature)?;

    let digest = Sha256::digest(public_key_bytes);
    let mut fp = String::with_capacity(64);
    for b in digest {
        fp.push_str(&format!("{b:02x}"));
    }
    Ok(fp)
}
