//! Priority-ordered, memory-budgeted, generation-safe inference scheduler.

use std::collections::{BinaryHeap, HashMap};
use std::cmp::Ordering;

use serde::{Deserialize, Serialize};

use crate::error::{EngineError, EngineResult, ProcessingIdentity};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum JobPriority {
    BackgroundIndex = 1,
    BackgroundChapter = 2,
    NearPrefetch = 3,
    PreviousPage = 4,
    NextPage = 5,
    CurrentVisiblePage = 6,
    CurrentVisibleRegion = 7,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MemoryMode {
    LowMemory,
    Balanced,
    Performance,
    CloudAssisted,
}

impl MemoryMode {
    pub fn max_concurrent_heavy_models(self) -> usize {
        match self {
            Self::LowMemory => 1,
            Self::Balanced => 2,
            Self::Performance => 3,
            Self::CloudAssisted => 1,
        }
    }

    pub fn prefetch_ahead_pages(self) -> u32 {
        match self {
            Self::LowMemory => 1,
            Self::Balanced => 2,
            Self::Performance => 4,
            Self::CloudAssisted => 2,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScheduledJob {
    pub identity: ProcessingIdentity,
    pub priority: JobPriority,
    pub model_id: String,
    pub estimated_ram_mb: u32,
}

impl Ord for ScheduledJob {
    fn cmp(&self, other: &Self) -> Ordering {
        self.priority
            .cmp(&other.priority)
            .then_with(|| self.identity.generation_id.cmp(&other.identity.generation_id))
    }
}

impl PartialOrd for ScheduledJob {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

pub struct InferenceScheduler {
    mode: MemoryMode,
    ram_budget_mb: u32,
    active_generation_by_page: HashMap<String, u64>,
    queue: BinaryHeap<ScheduledJob>,
}

impl InferenceScheduler {
    pub fn new(mode: MemoryMode, ram_budget_mb: u32) -> Self {
        Self {
            mode,
            ram_budget_mb: ram_budget_mb.max(128),
            active_generation_by_page: HashMap::new(),
            queue: BinaryHeap::new(),
        }
    }

    pub fn mode(&self) -> MemoryMode {
        self.mode
    }

    pub fn submit(&mut self, job: ScheduledJob) -> EngineResult<()> {
        if job.estimated_ram_mb > self.ram_budget_mb {
            return Err(EngineError::MemoryBudgetExceeded {
                required_mb: job.estimated_ram_mb,
                budget_mb: self.ram_budget_mb,
            });
        }
        let active = self
            .active_generation_by_page
            .get(&job.identity.page_id)
            .copied()
            .unwrap_or(0);
        if job.identity.generation_id < active {
            return Err(EngineError::Cancelled {
                generation_id: job.identity.generation_id,
            });
        }
        self.active_generation_by_page
            .insert(job.identity.page_id.clone(), job.identity.generation_id);
        self.queue.push(job);
        Ok(())
    }

    /// Pops the highest-priority non-stale job, dropping any superseded older generation.
    pub fn pop_next(&mut self) -> Option<ScheduledJob> {
        while let Some(job) = self.queue.pop() {
            let active = self
                .active_generation_by_page
                .get(&job.identity.page_id)
                .copied()
                .unwrap_or(0);
            if job.identity.is_fresh(active) {
                return Some(job);
            }
        }
        None
    }

    /// Validates whether a completed async result may commit to UI/cache.
    pub fn allow_commit(&self, identity: &ProcessingIdentity) -> bool {
        let active = self
            .active_generation_by_page
            .get(&identity.page_id)
            .copied()
            .unwrap_or(0);
        identity.is_fresh(active)
    }

    pub fn pending_len(&self) -> usize {
        self.queue.len()
    }
}
