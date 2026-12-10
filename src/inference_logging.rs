use serde::{Deserialize, Deserializer, Serialize, Serializer};
use sha2::{Digest, Sha256};
use std::fmt;
use std::future::Future;
use std::pin::Pin;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use tokio::sync::{mpsc, watch};
use tokio::task::JoinHandle;

use crate::metrics::Metrics;

mod spool;
pub(crate) use spool::{FileSpool, SpoolConfig, SpoolError};

const EVENT_SCHEMA_VERSION: u16 = 1;
const MAX_LABEL_BYTES: usize = 128;
const MAX_IDENTIFIER_BYTES: usize = 128;

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub(crate) struct SafeLabel(String);

impl SafeLabel {
    pub(crate) fn new(value: impl Into<String>) -> Result<Self, &'static str> {
        let value = value.into();
        let lower = value.to_ascii_lowercase();
        if value.is_empty() || value.len() > MAX_LABEL_BYTES || value.chars().any(char::is_control)
        {
            return Err("label must be nonempty, bounded, and control-free");
        }
        if [
            "authorization",
            "cookie",
            "set-cookie",
            "api-key",
            "x-api-key",
            "token",
            "secret",
            "password",
            "bearer",
            "body",
        ]
        .iter()
        .any(|needle| lower.contains(needle))
            || value.contains('{')
            || value.contains('}')
            || value.contains('\n')
            || value.contains('\r')
        {
            return Err("label resembles credential/header data or body text");
        }
        Ok(Self(value))
    }
}

impl Serialize for SafeLabel {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&self.0)
    }
}
impl<'de> Deserialize<'de> for SafeLabel {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        Self::new(String::deserialize(deserializer)?).map_err(serde::de::Error::custom)
    }
}
impl fmt::Display for SafeLabel {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub(crate) struct SafeIdentifier(String);
impl SafeIdentifier {
    pub(crate) fn new(value: impl Into<String>) -> Result<Self, &'static str> {
        let value = value.into();
        if value.is_empty()
            || value.len() > MAX_IDENTIFIER_BYTES
            || !value
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"-_.:/".contains(&b))
        {
            return Err("identifier must be nonempty and contain only safe identifier characters");
        }
        Ok(Self(value))
    }
}
impl TryFrom<String> for SafeIdentifier {
    type Error = &'static str;
    fn try_from(v: String) -> Result<Self, Self::Error> {
        Self::new(v)
    }
}
impl From<SafeIdentifier> for String {
    fn from(v: SafeIdentifier) -> String {
        v.0
    }
}
impl From<&str> for SafeIdentifier {
    fn from(v: &str) -> Self {
        Self::new(v).expect("internal identifier is valid")
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Protocol {
    OpenAiChatCompletions,
    OpenAiResponses,
    AnthropicMessages,
    Other,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Outcome {
    Success,
    Failure,
    Cancelled,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum ReasonCode {
    InvalidRequest,
    Unauthorized,
    RateLimited,
    ProviderError,
    Timeout,
    Internal,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "event_type", rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum RuntimeEvent {
    RequestAccepted {
        protocol: Protocol,
        model: Option<SafeLabel>,
    },
    RequestRejected {
        reason_code: ReasonCode,
    },
    AttemptStarted {
        provider_id: SafeLabel,
        model: SafeLabel,
    },
    AttemptFinished {
        outcome: Outcome,
        status_code: Option<u16>,
    },
    ContentStatusChanged {
        status: ContentStatus,
    },
    PipelineHealthChanged {
        pipeline_id: SafeIdentifier,
        health: PipelineHealth,
        reason_code: Option<ReasonCode>,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct InferenceLogEvent {
    pub event_id: String,
    pub request_id: SafeIdentifier,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub attempt_id: Option<SafeIdentifier>,
    pub timestamp_ms: i64,
    pub schema_version: u16,
    pub payload: RuntimeEvent,
}
impl InferenceLogEvent {
    pub(crate) fn new(
        request_id: SafeIdentifier,
        attempt_id: Option<SafeIdentifier>,
        sequence: u64,
        timestamp_ms: i64,
        payload: RuntimeEvent,
    ) -> Self {
        let event_id = stable_event_id(
            &request_id.0,
            attempt_id.as_ref().map(|v| v.0.as_str()),
            sequence,
        );
        Self {
            event_id,
            request_id,
            attempt_id,
            timestamp_ms,
            schema_version: EVENT_SCHEMA_VERSION,
            payload,
        }
    }
    pub(crate) fn pipeline_health(
        pipeline_id: &str,
        sequence: u64,
        timestamp_ms: i64,
        health: PipelineHealth,
    ) -> Self {
        let id =
            SafeIdentifier::new(format!("pipeline:{pipeline_id}")).expect("validated pipeline id");
        Self::new(
            id.clone(),
            None,
            sequence,
            timestamp_ms,
            RuntimeEvent::PipelineHealthChanged {
                pipeline_id: SafeIdentifier::new(pipeline_id).expect("validated pipeline id"),
                health,
                reason_code: None,
            },
        )
    }
}
pub(crate) fn stable_event_id(request_id: &str, attempt_id: Option<&str>, sequence: u64) -> String {
    let mut h = Sha256::new();
    for p in [request_id, attempt_id.unwrap_or("")] {
        h.update((p.len() as u64).to_be_bytes());
        h.update(p.as_bytes());
    }
    h.update(sequence.to_be_bytes());
    format!("evt-{:x}", h.finalize())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum ContentStage {
    ClientRequest,
    UpstreamRequest,
    UpstreamResponse,
    ClientResponse,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum ContentStatus {
    Disabled,
    Capturing,
    Queued,
    Spooling,
    Writing,
    Complete,
    ResponseInterrupted,
    CaptureFailed,
    WriteFailed,
    IntegrityFailed,
    Missing,
}
impl ContentStatus {
    pub(crate) fn can_transition_to(self, next: Self) -> bool {
        use ContentStatus::*;
        match self {
            Disabled => false,
            Capturing => matches!(
                next,
                Queued | Spooling | Writing | ResponseInterrupted | CaptureFailed | Missing
            ),
            Queued => matches!(next, Spooling | Writing | WriteFailed | Missing),
            Spooling => matches!(next, Queued | Writing | WriteFailed | Missing),
            Writing => matches!(next, WriteFailed | IntegrityFailed | Missing),
            _ => false,
        }
    }
}
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub(crate) struct ContentManifest {
    pub record_id: String,
    pub request_id: String,
    pub schema_version: u16,
    pub stage: ContentStage,
    pub status: ContentStatus,
    pub chunk_count: u64,
    pub total_bytes: u64,
    pub sha256: String,
}
impl<'de> Deserialize<'de> for ContentManifest {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct StoredManifest {
            record_id: String,
            request_id: String,
            schema_version: u16,
            stage: ContentStage,
            status: ContentStatus,
            chunk_count: u64,
            total_bytes: u64,
            sha256: String,
        }
        let value = StoredManifest::deserialize(deserializer)?;
        if value.status == ContentStatus::Complete {
            return Err(serde::de::Error::custom(
                "complete manifests require chunk verification",
            ));
        }
        Ok(Self {
            record_id: value.record_id,
            request_id: value.request_id,
            schema_version: value.schema_version,
            stage: value.stage,
            status: value.status,
            chunk_count: value.chunk_count,
            total_bytes: value.total_bytes,
            sha256: value.sha256,
        })
    }
}
impl ContentManifest {
    pub(crate) fn mark_complete(
        mut self,
        proof: VerifiedContentAggregate,
    ) -> Result<Self, &'static str> {
        if proof.record_id != self.record_id
            || proof.chunk_count != self.chunk_count
            || proof.total_bytes != self.total_bytes
            || proof.sha256 != self.sha256
            || self.status != ContentStatus::Writing
        {
            return Err("verified aggregate does not match manifest");
        }
        self.status = ContentStatus::Complete;
        Ok(self)
    }
}
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ContentChunk {
    pub chunk_id: String,
    pub record_id: String,
    pub request_id: String,
    pub attempt_id: Option<String>,
    pub stage: ContentStage,
    pub sequence: u64,
    pub byte_length: u64,
    pub sha256: String,
    pub encoding: String,
    pub content: Vec<u8>,
}
#[derive(Debug)]
pub(crate) struct VerifiedContentAggregate {
    record_id: String,
    chunk_count: u64,
    total_bytes: u64,
    sha256: String,
}
impl VerifiedContentAggregate {
    pub(crate) fn verify(
        manifest: &ContentManifest,
        chunks: &[ContentChunk],
    ) -> Result<Self, &'static str> {
        if chunks.len() as u64 != manifest.chunk_count {
            return Err("chunk count mismatch");
        }
        let mut bytes = Vec::new();
        for (i, chunk) in chunks.iter().enumerate() {
            if chunk.record_id != manifest.record_id
                || chunk.request_id != manifest.request_id
                || chunk.stage != manifest.stage
                || chunk.sequence != i as u64
                || chunk.byte_length != chunk.content.len() as u64
                || format!("{:x}", Sha256::digest(&chunk.content)) != chunk.sha256
            {
                return Err("chunk integrity mismatch");
            }
            bytes.extend_from_slice(&chunk.content);
        }
        let sha256 = format!("{:x}", Sha256::digest(&bytes));
        if bytes.len() as u64 != manifest.total_bytes || sha256 != manifest.sha256 {
            return Err("aggregate integrity mismatch");
        }
        Ok(Self {
            record_id: manifest.record_id.clone(),
            chunk_count: chunks.len() as u64,
            total_bytes: bytes.len() as u64,
            sha256,
        })
    }
}
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum PipelineHealth {
    #[default]
    Starting,
    Ready,
    Degraded,
    Unavailable,
}
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PipelineMetricsSnapshot {
    pub queue_depth: u64,
    pub queued_events: u64,
    pub capture_failures: u64,
    pub write_failures: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SubmitOutcome {
    Queued,
    QueueFull,
    Closed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "record_type", rename_all = "snake_case")]
pub(crate) enum ContentRecord {
    Chunks {
        manifest: ContentManifest,
        chunks: Vec<ContentChunk>,
    },
}

pub(crate) trait InferenceLogSink: Send + Sync + 'static {
    fn write_runtime<'a>(
        &'a self,
        event: &'a InferenceLogEvent,
    ) -> Pin<Box<dyn Future<Output = Result<(), String>> + Send + 'a>>;
    fn write_content<'a>(
        &'a self,
        record: &'a ContentRecord,
    ) -> Pin<Box<dyn Future<Output = Result<(), String>> + Send + 'a>>;
}

#[derive(Debug, Clone)]
pub(crate) struct PipelineConfig {
    pub queue_capacity: usize,
    pub sink_timeout: Duration,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(crate) struct ShutdownReport {
    pub remaining_events: u64,
    pub drained: bool,
    pub spooled_events: u64,
    pub failed_to_spool: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "item_type", content = "item", rename_all = "snake_case")]
enum PipelineItem {
    Runtime(InferenceLogEvent),
    Content(ContentRecord),
}

#[derive(Default)]
struct PipelineState {
    health: PipelineHealth,
    queue_depth: u64,
    in_flight: u64,
    queued_events: u64,
    capture_failures: u64,
    write_failures: u64,
    accepting: bool,
    spooled_events: u64,
    failed_to_spool: u64,
}

#[derive(Clone)]
pub(crate) struct InferenceLogHandle {
    sender: mpsc::Sender<PipelineItem>,
    state: Arc<Mutex<PipelineState>>,
    stop: watch::Sender<bool>,
    worker: Arc<Mutex<Option<JoinHandle<()>>>>,
    metrics: Arc<Metrics>,
}

pub(crate) struct InferenceLogPipeline;

impl InferenceLogPipeline {
    pub(crate) fn start(
        config: PipelineConfig,
        sink: Arc<dyn InferenceLogSink>,
        spool: Option<Arc<FileSpool>>,
        metrics: Arc<Metrics>,
    ) -> InferenceLogHandle {
        let capacity = config.queue_capacity.max(1);
        let (sender, receiver) = mpsc::channel::<PipelineItem>(capacity);
        let (stop, stop_receiver) = watch::channel(false);
        let state = Arc::new(Mutex::new(PipelineState {
            health: PipelineHealth::Starting,
            accepting: true,
            ..PipelineState::default()
        }));
        let worker_state = Arc::clone(&state);
        let worker_metrics = Arc::clone(&metrics);
        let worker = tokio::spawn(run_worker(
            receiver,
            stop_receiver,
            worker_state,
            worker_metrics,
            sink,
            spool,
            config.sink_timeout,
        ));
        InferenceLogHandle {
            sender,
            state,
            stop,
            worker: Arc::new(Mutex::new(Some(worker))),
            metrics,
        }
    }
}

async fn run_worker(
    mut receiver: mpsc::Receiver<PipelineItem>,
    mut stop: watch::Receiver<bool>,
    state: Arc<Mutex<PipelineState>>,
    metrics: Arc<Metrics>,
    sink: Arc<dyn InferenceLogSink>,
    spool: Option<Arc<FileSpool>>,
    sink_timeout: Duration,
) {
    if let Some(spool) = spool.as_ref() {
        match spool.entries() {
            Ok(paths) => {
                for path in paths {
                    let claimed = match spool.claim(&path) {
                        Ok(path) => path,
                        Err(_) => {
                            metrics.record_inference_log_failure("runtime", "replay");
                            state.lock().expect("pipeline lock poisoned").health =
                                PipelineHealth::Degraded;
                            continue;
                        }
                    };
                    {
                        let mut current = state.lock().expect("pipeline lock poisoned");
                        current.in_flight = current.in_flight.saturating_add(1);
                    }
                    let delivered = match spool.read(&claimed) {
                        Ok((_, bytes)) => match serde_json::from_slice::<PipelineItem>(&bytes) {
                            Ok(item) => {
                                tokio::time::timeout(sink_timeout, write_item(sink.as_ref(), &item))
                                    .await
                                    .is_ok_and(|result| result.is_ok())
                            }
                            Err(_) => false,
                        },
                        Err(_) => false,
                    };
                    let mut current = state.lock().expect("pipeline lock poisoned");
                    current.in_flight = current.in_flight.saturating_sub(1);
                    if delivered && spool.ack(&claimed).is_ok() {
                        continue;
                    }
                    current.health = PipelineHealth::Degraded;
                    metrics.record_inference_log_failure("runtime", "replay");
                }
            }
            Err(_) => {
                state.lock().expect("pipeline lock poisoned").health = PipelineHealth::Degraded;
                metrics.record_inference_log_failure("runtime", "replay");
            }
        }
    }
    if state.lock().expect("pipeline lock poisoned").health == PipelineHealth::Starting {
        state.lock().expect("pipeline lock poisoned").health = PipelineHealth::Ready;
    }

    loop {
        let item = tokio::select! {
            biased;
            changed = stop.changed() => {
                if changed.is_ok() && *stop.borrow() { None } else { continue }
            }
            item = receiver.recv() => item,
        };
        let Some(item) = item else { break };
        {
            let mut current = state.lock().expect("pipeline lock poisoned");
            current.queue_depth = current.queue_depth.saturating_sub(1);
            current.in_flight = current.in_flight.saturating_add(1);
            metrics.set_inference_log_queue_depth(current.queue_depth);
        }
        let kind = if matches!(item, PipelineItem::Content(_)) {
            "content"
        } else {
            "runtime"
        };
        let result = tokio::select! {
            biased;
            changed = stop.changed() => {
                if changed.is_ok() && *stop.borrow() { Err("worker shutdown".to_owned()) }
                else { Err("stop channel closed".to_owned()) }
            }
            result = tokio::time::timeout(sink_timeout, write_item(sink.as_ref(), &item)) => {
                result.map_err(|_| "sink timeout".to_owned()).and_then(|result| result)
            }
        };
        let spooled = if result.is_err() {
            spool_item(spool.as_deref(), &item)
        } else {
            false
        };
        let mut current = state.lock().expect("pipeline lock poisoned");
        current.in_flight = current.in_flight.saturating_sub(1);
        if result.is_err() {
            current.write_failures = current.write_failures.saturating_add(1);
            current.health = PipelineHealth::Degraded;
            let stage = if result
                .as_ref()
                .err()
                .is_some_and(|error| error == "sink timeout")
            {
                "sink_timeout"
            } else if result
                .as_ref()
                .err()
                .is_some_and(|error| error == "worker shutdown")
            {
                "worker_shutdown"
            } else {
                "sink"
            };
            metrics.record_inference_log_failure(kind, stage);
            if spooled {
                current.spooled_events = current.spooled_events.saturating_add(1);
            } else {
                current.failed_to_spool = current.failed_to_spool.saturating_add(1);
                metrics.record_inference_log_failure(kind, "spool");
            }
        }
        if *stop.borrow() {
            break;
        }
    }

    while let Ok(item) = receiver.try_recv() {
        let spooled = spool_item(spool.as_deref(), &item);
        let mut current = state.lock().expect("pipeline lock poisoned");
        current.queue_depth = current.queue_depth.saturating_sub(1);
        if spooled {
            current.spooled_events = current.spooled_events.saturating_add(1);
        } else {
            current.failed_to_spool = current.failed_to_spool.saturating_add(1);
            metrics.record_inference_log_failure(
                if matches!(item, PipelineItem::Content(_)) {
                    "content"
                } else {
                    "runtime"
                },
                "spool",
            );
        }
    }
    let mut current = state.lock().expect("pipeline lock poisoned");
    current.accepting = false;
    current.health = PipelineHealth::Unavailable;
}

fn spool_item(spool: Option<&FileSpool>, item: &PipelineItem) -> bool {
    let Some(spool) = spool else { return false };
    serde_json::to_vec(item)
        .ok()
        .and_then(|bytes| spool.append(&spool_item_id(item), &bytes).ok())
        .is_some()
}

async fn write_item(sink: &dyn InferenceLogSink, item: &PipelineItem) -> Result<(), String> {
    match item {
        PipelineItem::Runtime(event) => sink.write_runtime(event).await,
        PipelineItem::Content(record) => sink.write_content(record).await,
    }
}

fn spool_item_id(item: &PipelineItem) -> String {
    match item {
        PipelineItem::Runtime(event) => event.event_id.clone(),
        PipelineItem::Content(ContentRecord::Chunks { manifest, .. }) => {
            format!("content:{}", manifest.record_id)
        }
    }
}

impl InferenceLogHandle {
    pub(crate) fn unavailable(metrics: Arc<Metrics>) -> Self {
        let (sender, receiver) = mpsc::channel(1);
        drop(receiver);
        let (stop, _) = watch::channel(true);
        Self {
            sender,
            state: Arc::new(Mutex::new(PipelineState {
                health: PipelineHealth::Unavailable,
                accepting: false,
                ..PipelineState::default()
            })),
            stop,
            worker: Arc::new(Mutex::new(None)),
            metrics,
        }
    }

    pub(crate) fn submit_runtime(&self, event: InferenceLogEvent) -> SubmitOutcome {
        self.submit(PipelineItem::Runtime(event), false)
    }

    pub(crate) fn submit_content(&self, record: ContentRecord) -> SubmitOutcome {
        self.submit(PipelineItem::Content(record), true)
    }

    fn submit(&self, item: PipelineItem, content: bool) -> SubmitOutcome {
        let mut state = self.state.lock().expect("pipeline lock poisoned");
        if !state.accepting {
            self.metrics.record_inference_log_failure(
                if content { "content" } else { "runtime" },
                "closed",
            );
            return SubmitOutcome::Closed;
        }
        match self.sender.try_send(item) {
            Ok(()) => {
                state.queue_depth = state.queue_depth.saturating_add(1);
                state.queued_events = state.queued_events.saturating_add(1);
                self.metrics
                    .set_inference_log_queue_depth(state.queue_depth);
                SubmitOutcome::Queued
            }
            Err(mpsc::error::TrySendError::Full(_)) => {
                if content {
                    state.capture_failures = state.capture_failures.saturating_add(1);
                } else {
                    state.write_failures = state.write_failures.saturating_add(1);
                }
                self.metrics.record_inference_log_failure(
                    if content { "content" } else { "runtime" },
                    "queue_full",
                );
                state.health = PipelineHealth::Degraded;
                SubmitOutcome::QueueFull
            }
            Err(mpsc::error::TrySendError::Closed(_)) => {
                self.metrics.record_inference_log_failure(
                    if content { "content" } else { "runtime" },
                    "closed",
                );
                SubmitOutcome::Closed
            }
        }
    }

    pub(crate) fn health(&self) -> PipelineHealth {
        self.state.lock().expect("pipeline lock poisoned").health
    }

    pub(crate) fn metrics(&self) -> PipelineMetricsSnapshot {
        let state = self.state.lock().expect("pipeline lock poisoned");
        PipelineMetricsSnapshot {
            queue_depth: state.queue_depth,
            queued_events: state.queued_events,
            capture_failures: state.capture_failures,
            write_failures: state.write_failures,
        }
    }

    pub(crate) async fn shutdown(&self, timeout: Duration) -> ShutdownReport {
        self.state.lock().expect("pipeline lock poisoned").accepting = false;
        let _ = self.stop.send(true);
        let worker = self
            .worker
            .lock()
            .expect("pipeline worker lock poisoned")
            .take();
        if let Some(worker) = worker {
            let _ = tokio::time::timeout(timeout, worker).await;
        }
        let state = self.state.lock().expect("pipeline lock poisoned");
        let remaining = state.queue_depth.saturating_add(state.in_flight);
        ShutdownReport {
            remaining_events: remaining,
            drained: remaining == 0 && state.failed_to_spool == 0,
            spooled_events: state.spooled_events,
            failed_to_spool: state.failed_to_spool,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn persisted_event_round_trips_with_stable_identity_fields() {
        let e = InferenceLogEvent::new(
            "request-123".into(),
            Some("attempt-2".into()),
            1,
            1_780_000_000_000,
            RuntimeEvent::RequestAccepted {
                protocol: Protocol::AnthropicMessages,
                model: Some(SafeLabel::new("model-x").unwrap()),
            },
        );
        let v = serde_json::to_value(&e).unwrap();
        let d: InferenceLogEvent = serde_json::from_value(v.clone()).unwrap();
        assert_eq!(d, e);
        for k in [
            "event_id",
            "request_id",
            "attempt_id",
            "timestamp_ms",
            "schema_version",
            "payload",
        ] {
            assert!(v.get(k).is_some());
        }
        assert_eq!(v["schema_version"], 1);
    }
    #[test]
    fn event_identity_is_idempotent_for_same_key_and_differs_for_distinct_keys() {
        assert_eq!(stable_event_id("r", None, 1), stable_event_id("r", None, 1));
        assert_ne!(stable_event_id("r", None, 1), stable_event_id("r", None, 2));
        assert_ne!(
            stable_event_id("r", Some("a"), 1),
            stable_event_id("r", Some("b"), 1)
        );
    }
    #[test]
    fn runtime_payload_rejects_bodies_headers_and_open_protocol_strings() {
        let e = RuntimeEvent::RequestAccepted {
            protocol: Protocol::AnthropicMessages,
            model: Some(SafeLabel::new("model-x").unwrap()),
        };
        let mut v = serde_json::to_value(e).unwrap();
        for f in ["body", "headers", "authorization", "x-api-key", "cookie"] {
            let mut x = v.clone();
            x[f] = json!("secret");
            assert!(serde_json::from_value::<RuntimeEvent>(x).is_err());
        }
        v["protocol"] = json!("prompt text");
        assert!(serde_json::from_value::<RuntimeEvent>(v).is_err());
    }
    #[test]
    fn labels_reject_empty_long_control_and_obvious_sensitive_values() {
        for s in [
            "",
            "Authorization",
            "Bearer secret",
            "x-api-key",
            "body-sized text",
            "a\nb",
        ] {
            assert!(SafeLabel::new(s).is_err(), "{s:?}");
        }
        assert!(SafeLabel::new(&"x".repeat(129)).is_err());
        assert!(SafeLabel::new("provider-x").is_ok());
    }
    #[test]
    fn pipeline_health_is_correlated_in_common_envelope() {
        let v = serde_json::to_value(InferenceLogEvent::pipeline_health(
            "pipe-1",
            2,
            99,
            PipelineHealth::Ready,
        ))
        .unwrap();
        assert_eq!(v["request_id"], "pipeline:pipe-1");
        assert_eq!(v["payload"]["pipeline_id"], "pipe-1");
        assert_eq!(v["payload"]["event_type"], "pipeline_health_changed");
    }
    #[test]
    fn writing_rejects_generic_completion_but_verified_aggregate_can_complete() {
        assert!(!ContentStatus::Writing.can_transition_to(ContentStatus::Complete));

        let mut m = ContentManifest {
            record_id: "r".into(),
            request_id: "q".into(),
            schema_version: 1,
            stage: ContentStage::ClientRequest,
            status: ContentStatus::Writing,
            chunk_count: 1,
            total_bytes: 3,
            sha256: format!("{:x}", Sha256::digest(b"abc")),
        };
        let c = ContentChunk {
            chunk_id: "c".into(),
            record_id: "r".into(),
            request_id: "q".into(),
            attempt_id: None,
            stage: m.stage,
            sequence: 0,
            byte_length: 3,
            sha256: format!("{:x}", Sha256::digest(b"abc")),
            encoding: "identity".into(),
            content: b"abc".to_vec(),
        };
        let proof = VerifiedContentAggregate::verify(&m, &[c]).unwrap();
        m = m.mark_complete(proof).unwrap();
        assert_eq!(m.status, ContentStatus::Complete);
        let mut v = serde_json::to_value(&m).unwrap();
        v["status"] = json!("complete");
        assert!(serde_json::from_value::<ContentManifest>(v).is_err());
    }
    #[test]
    fn content_stages_and_statuses_have_exact_serialized_values() {
        for (x, s) in [
            (ContentStage::ClientRequest, "client_request"),
            (ContentStage::UpstreamRequest, "upstream_request"),
            (ContentStage::UpstreamResponse, "upstream_response"),
            (ContentStage::ClientResponse, "client_response"),
        ] {
            assert_eq!(serde_json::to_string(&x).unwrap(), format!("\"{s}\""));
        }
        for (x, s) in [
            (ContentStatus::Disabled, "disabled"),
            (ContentStatus::Capturing, "capturing"),
            (ContentStatus::Queued, "queued"),
            (ContentStatus::Spooling, "spooling"),
            (ContentStatus::Writing, "writing"),
            (ContentStatus::Complete, "complete"),
            (ContentStatus::ResponseInterrupted, "response_interrupted"),
            (ContentStatus::CaptureFailed, "capture_failed"),
            (ContentStatus::WriteFailed, "write_failed"),
            (ContentStatus::IntegrityFailed, "integrity_failed"),
            (ContentStatus::Missing, "missing"),
        ] {
            assert_eq!(serde_json::to_string(&x).unwrap(), format!("\"{s}\""));
        }
    }
    #[tokio::test]
    async fn pipeline_submit_is_bounded_and_shutdown_reports_pending_work() {
        let pipeline = InferenceLogPipeline::start(
            PipelineConfig {
                queue_capacity: 1,
                sink_timeout: Duration::from_secs(2),
            },
            Arc::new(TestSink {
                delay: Duration::from_secs(1),
            }),
            None,
            Arc::new(Metrics::new()),
        );
        let event = test_event(1);
        assert_eq!(
            pipeline.submit_runtime(event.clone()),
            SubmitOutcome::Queued
        );
        assert_eq!(pipeline.submit_runtime(event), SubmitOutcome::QueueFull);
        assert_eq!(pipeline.metrics().write_failures, 1);
        let report = pipeline.shutdown(Duration::from_millis(1)).await;
        assert!(!report.drained);
        assert_eq!(report.remaining_events, 0);
        assert!(report.failed_to_spool > 0);
    }

    fn test_event(sequence: u64) -> InferenceLogEvent {
        InferenceLogEvent::new(
            SafeIdentifier::new("request-1").unwrap(),
            None,
            sequence,
            1,
            RuntimeEvent::RequestAccepted {
                protocol: Protocol::AnthropicMessages,
                model: Some(SafeLabel::new("model").unwrap()),
            },
        )
    }

    struct TestSink {
        delay: Duration,
    }
    impl InferenceLogSink for TestSink {
        fn write_runtime<'a>(
            &'a self,
            _event: &'a InferenceLogEvent,
        ) -> Pin<Box<dyn Future<Output = Result<(), String>> + Send + 'a>> {
            Box::pin(async move {
                tokio::time::sleep(self.delay).await;
                Ok(())
            })
        }

        fn write_content<'a>(
            &'a self,
            _record: &'a ContentRecord,
        ) -> Pin<Box<dyn Future<Output = Result<(), String>> + Send + 'a>> {
            Box::pin(async { Ok(()) })
        }
    }
}
