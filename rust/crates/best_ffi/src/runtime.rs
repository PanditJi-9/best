use std::path::Path;
use std::sync::{Arc, Mutex, OnceLock};

use best_store::Store;
use tokio::runtime::Runtime;

use crate::contracts::{FeatureFlagsSnapshot, HealthSnapshot};

static TOKIO_RUNTIME: OnceLock<Runtime> = OnceLock::new();
static APP_RUNTIME: OnceLock<Mutex<Option<AppRuntime>>> = OnceLock::new();

/// Single process-wide Tokio runtime shared across every Rust subsystem.
pub fn global_tokio() -> Result<&'static Runtime, String> {
    if let Some(rt) = TOKIO_RUNTIME.get() {
        return Ok(rt);
    }
    let built = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .thread_name("best-tokio")
        .enable_all()
        .build()
        .map_err(|e| format!("failed to start Tokio runtime: {e}"))?;
    let _ = TOKIO_RUNTIME.set(built);
    TOKIO_RUNTIME
        .get()
        .ok_or_else(|| "Tokio runtime initialization race failed".to_string())
}

pub struct AppRuntime {
    pub store: Arc<Mutex<Store>>,
    pub cache_dir: String,
    pub last_trim_pressure: u8,
}

impl AppRuntime {
    pub fn snapshot(&self) -> Result<HealthSnapshot, String> {
        let store = self
            .store
            .lock()
            .map_err(|_| "store mutex poisoned".to_string())?;
        let ver = store.schema_version();
        let tables = store.list_tables().map_err(|e| e.to_string())?;
        Ok(HealthSnapshot {
            runtime_version: env!("CARGO_PKG_VERSION").to_string(),
            schema_major: ver.major,
            schema_minor: ver.minor,
            wal_enabled: store.wal_enabled(),
            table_count: tables.len(),
            cache_dir: self.cache_dir.clone(),
            features: FeatureFlagsSnapshot::current(),
        })
    }
}

fn slot() -> &'static Mutex<Option<AppRuntime>> {
    APP_RUNTIME.get_or_init(|| Mutex::new(None))
}

pub fn init(db_path: &Path, cache_dir: String) -> Result<HealthSnapshot, String> {
    let _ = global_tokio()?;
    let store = Store::open(db_path).map_err(|e| e.to_string())?;
    let runtime = AppRuntime {
        store: Arc::new(Mutex::new(store)),
        cache_dir,
        last_trim_pressure: 0,
    };
    let snapshot = runtime.snapshot()?;
    let mut guard = slot()
        .lock()
        .map_err(|_| "runtime mutex poisoned".to_string())?;
    *guard = Some(runtime);
    Ok(snapshot)
}

pub fn health() -> Result<HealthSnapshot, String> {
    let guard = slot()
        .lock()
        .map_err(|_| "runtime mutex poisoned".to_string())?;
    let runtime = guard
        .as_ref()
        .ok_or_else(|| "runtime has not been initialized".to_string())?;
    runtime.snapshot()
}

pub fn trim_memory(pressure_level: u8) -> Result<(), String> {
    let mut guard = slot()
        .lock()
        .map_err(|_| "runtime mutex poisoned".to_string())?;
    if let Some(runtime) = guard.as_mut() {
        runtime.last_trim_pressure = pressure_level;
    }
    Ok(())
}

pub fn shutdown() -> Result<(), String> {
    let mut guard = slot()
        .lock()
        .map_err(|_| "runtime mutex poisoned".to_string())?;
    *guard = None;
    Ok(())
}
