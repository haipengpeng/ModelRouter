// 处理大语言模型（LLM）的 API 请求，特别是在 OpenAI 和 Anthropic 两种不同的 API 格式之间进行协议转换、流式处理（SSE）以及账单/用量追踪。

use std::{collections::BTreeMap, pin::Pin};

use async_stream::try_stream;
use axum::{
    Json,
    http::HeaderMap,
    response::{
        IntoResponse, Response,
        sse::{Event, KeepAlive, Sse},
    },
};
use futures_util::{Stream, StreamExt};
use serde_json::{Value, json};

use crate::{
    config::ResolvedProvider,
    error::AppError,
    exchange::{ExchangeRequest, anthropic_response_to_openai},
    http::{Header, SseFrame, SseFrameStream},
    pricing::{self, USAGE_HEADER},
    providers::{openai_client_stream::anthropic_stream_to_openai, openai_stream::text_delta},
    routes::AppState,
    stream_lifecycle::StreamLifecycle,
    types::{AnthropicRequest, anthropic_error_event, anthropic_request_value},
    tool_use::{ToolProtocol, ToolResponsePolicy},
};

async fn collect_and_validate_anthropic_tool_stream(
    mut frames: SseFrameStream,
    policy: &ToolResponsePolicy,
) -> Result<Vec<SseFrame>, AppError> {
    let mut collected = Vec::new();
    let mut blocks = BTreeMap::<usize, Value>::new();
    let mut tool_arguments = BTreeMap::<usize, String>::new();
    let mut saw_message_stop = false;
    let mut usage = None;
    while let Some(frame) = frames.next().await {
        let frame = frame?;
        for line in frame.data.lines().map(str::trim).filter(|line| !line.is_empty()) {
            let Ok(event) = serde_json::from_str::<Value>(line) else {
                continue;
            };
            usage = event
                .get("message")
                .and_then(pricing::anthropic_usage_if_present)
                .or_else(|| pricing::anthropic_usage_if_present(&event))
                .or(usage);
            match event.get("type").and_then(Value::as_str) {
                Some("content_block_start") => {
                    if let (Some(index), Some(block)) = (
                        event.get("index").and_then(Value::as_u64),
                        event.get("content_block"),
                    ) {
                        blocks.insert(index as usize, block.clone());
                    }
                }
                Some("content_block_delta")
                    if event
                        .get("delta")
                        .and_then(|delta| delta.get("type"))
                        .and_then(Value::as_str)
                        == Some("input_json_delta") =>
                {
                    let index = event.get("index").and_then(Value::as_u64).unwrap_or(0) as usize;
                    let partial = event
                        .get("delta")
                        .and_then(|delta| delta.get("partial_json"))
                        .and_then(Value::as_str)
                        .unwrap_or("");
                    tool_arguments.entry(index).or_default().push_str(partial);
                }
                Some("message_stop") => saw_message_stop = true,
                _ => {}
            }
        }
        collected.push(frame);
    }
    if !saw_message_stop {
        return Err(AppError::UpstreamProtocol(
            "Anthropic stream ended without a message_stop event".to_owned(),
        ));
    }
    for (index, raw) in tool_arguments {
        if let Some(block) = blocks.get_mut(&index) {
            block["input"] = serde_json::from_str(&raw).unwrap_or(Value::Null);
        }
    }
    policy
        .validate_anthropic_response(&json!({
            "content": blocks.into_values().collect::<Vec<_>>()
        }))
        .map_err(|error| AppError::UndeclaredToolCall {
            calls: error.calls,
            allowed_names: policy.allowed_names(),
            usage,
            correction_allowed: policy.correction_allowed(),
        })?;
    Ok(collected)
}

pub async fn chat_completions(
    state: AppState,
    resolved: ResolvedProvider,
    request: ExchangeRequest,
    client_headers: &HeaderMap,
    stream_lifecycle: StreamLifecycle,
) -> Result<Response, AppError> {
    let mut body = request.to_anthropic_request(&resolved.model, request.stream)?;
    apply_provider_request_compatibility(&resolved.provider_id, &mut body);
    let tool_policy = ToolResponsePolicy::from_outbound_body_with_mode(
        ToolProtocol::Anthropic,
        &body,
        resolved.tool_validation_mode,
    )?;
    let headers = headers(&resolved.provider, client_headers)?;
    let url = resolved.provider.endpoint("/v1/messages");

    if request.stream {
        let include_usage = request.include_stream_usage();
        if tool_policy.requires_response_validation() {
            let frames = state.transport.post_json_sse(url, headers, body).await?;
            let frames = collect_and_validate_anthropic_tool_stream(frames, &tool_policy).await?;
            let events = anthropic_stream_to_openai(
                Box::pin(futures_util::stream::iter(
                    frames.into_iter().map(Ok::<_, AppError>),
                )),
                request.requested_model.clone(),
                include_usage,
                stream_lifecycle,
            );
            return Ok(Sse::new(events)
                .keep_alive(KeepAlive::default())
                .into_response());
        }
        let frames = state.transport.post_json_sse(url, headers, body).await?;
        let events = anthropic_stream_to_openai(
            frames,
            request.requested_model.clone(),
            include_usage,
            stream_lifecycle,
        );
        Ok(Sse::new(events)
            .keep_alive(KeepAlive::default())
            .into_response())
    } else {
        let upstream = state.transport.post_json(&url, &headers, &body).await?;
        let usage = pricing::anthropic_usage_if_present(&upstream);
        if tool_policy.requires_response_validation() {
            tool_policy
                .validate_anthropic_response(&upstream)
                .map_err(|error| AppError::UndeclaredToolCall {
                    calls: error.calls,
                    allowed_names: tool_policy.allowed_names(),
                    usage,
                    correction_allowed: tool_policy.correction_allowed(),
                })?;
        }
        let converted = anthropic_response_to_openai(&upstream, &request.requested_model)?;
        stream_lifecycle.observe_openai_response(&converted);
        let mut response = Json(converted).into_response();
        if let Some(usage) = usage {
            response.headers_mut().insert(
                USAGE_HEADER,
                pricing::usage_header_value(&resolved.model, usage, resolved.provider.pricing)?,
            );
        }
        Ok(response)
    }
}

fn apply_provider_request_compatibility(provider_id: &str, body: &mut Value) {
    if provider_id != "deepseek" || body.get("thinking").is_some() {
        return;
    }
    if let Some(body) = body.as_object_mut() {
        // This function is used only by the OpenAI Chat Completions -> Anthropic
        // conversion path. DeepSeek's Anthropic endpoint enables thinking by
        // default, but OpenAI messages cannot round-trip Anthropic thinking
        // blocks. That breaks multi-turn tool conversations and forced tool
        // choice. Disable thinking for this lossy protocol bridge; native
        // /v1/messages requests bypass this compatibility rule entirely.
        body.insert(
            "thinking".to_owned(),
            serde_json::json!({ "type": "disabled" }),
        );
    }
}

pub async fn messages(
    state: AppState,
    resolved: ResolvedProvider,
    request: AnthropicRequest,
    client_headers: &HeaderMap,
    stream_lifecycle: StreamLifecycle,
) -> Result<Response, AppError> {
    let body = anthropic_request_value(&request, &resolved.model)?;
    let tool_policy = ToolResponsePolicy::from_outbound_body_with_mode(
        ToolProtocol::Anthropic,
        &body,
        resolved.tool_validation_mode,
    )?;
    let headers = headers(&resolved.provider, client_headers)?;
    let url = resolved.provider.endpoint("/v1/messages");

    if request.stream.unwrap_or(false) {
        if tool_policy.requires_response_validation() {
            let frames = state.transport.post_json_sse(url, headers, body).await?;
            let frames = collect_and_validate_anthropic_tool_stream(frames, &tool_policy).await?;
            let events: Pin<Box<dyn Stream<Item = Result<Event, AppError>> + Send>> =
                Box::pin(normalize_anthropic_stream(
                    Box::pin(futures_util::stream::iter(
                        frames.into_iter().map(Ok::<_, AppError>),
                    )),
                    resolved.provider.deduplicate_stream_text,
                    stream_lifecycle,
                ));
            return Ok(Sse::new(events)
                .keep_alive(KeepAlive::default())
                .into_response());
        }
        let frames = state.transport.post_json_sse(url, headers, body).await?;
        let events: Pin<Box<dyn Stream<Item = Result<Event, AppError>> + Send>> =
            Box::pin(normalize_anthropic_stream(
                frames,
                resolved.provider.deduplicate_stream_text,
                stream_lifecycle,
            ));
        Ok(Sse::new(events)
            .keep_alive(KeepAlive::default())
            .into_response())
    } else {
        let response = state.transport.post_json(&url, &headers, &body).await?;
        let usage = pricing::anthropic_usage_if_present(&response);
        tool_policy
            .validate_anthropic_response(&response)
            .map_err(|error| AppError::UndeclaredToolCall {
                calls: error.calls,
                allowed_names: tool_policy.allowed_names(),
                usage,
                correction_allowed: tool_policy.correction_allowed(),
            })?;
        stream_lifecycle.observe_anthropic_response(&response);
        let mut response = Json(response).into_response();
        if let Some(usage) = usage {
            response.headers_mut().insert(
                USAGE_HEADER,
                pricing::usage_header_value(&resolved.model, usage, resolved.provider.pricing)?,
            );
        }
        Ok(response)
    }
}

pub(crate) fn headers(
    provider: &crate::config::ProviderConfig,
    client_headers: &HeaderMap,
) -> Result<Vec<Header>, AppError> {
    let mut headers = Vec::new();

    if let Some(api_key) = provider.api_key()? {
        headers.push(("x-api-key".to_owned(), api_key.to_owned()));
    }

    headers.push((
        "anthropic-version".to_owned(),
        client_header(client_headers, "anthropic-version")
            .unwrap_or_else(|| "2023-06-01".to_owned()),
    ));

    for name in ["anthropic-beta", "x-request-id"] {
        if let Some(value) = client_header(client_headers, name) {
            headers.push((name.to_owned(), value));
        }
    }

    Ok(headers)
}

fn client_header(headers: &HeaderMap, name: &str) -> Option<String> {
    headers
        .get(name)
        .and_then(|value| value.to_str().ok())
        .map(ToOwned::to_owned)
}

fn normalize_anthropic_stream(
    mut frames: SseFrameStream,
    deduplicate_stream_text: bool,
    stream_lifecycle: StreamLifecycle,
) -> impl Stream<Item = Result<Event, AppError>> + Send {
    try_stream! {
        let mut block_types = BTreeMap::<usize, String>::new();
        let mut text_seen = BTreeMap::<usize, String>::new();
        let mut saw_event = false;
        let mut saw_message_stop = false;
        let mut tool_call_count = 0usize;
        let mut text_present = false;

        while let Some(result) = frames.next().await {
            let frame = match result {
                Ok(frame) => frame,
                Err(err) => {
                    if saw_message_stop {
                        return;
                    }
                    stream_lifecycle.mark_failed(err.to_string());
                    yield anthropic_error_event(&err)?;
                    return;
                }
            };

            let lines = frame
                .data
                .lines()
                .map(str::trim)
                .filter(|line| !line.is_empty())
                .map(ToOwned::to_owned)
                .collect::<Vec<_>>();

            for line in lines {
                if line == "[DONE]" {
                    yield event_with_metadata(
                        &frame,
                        frame.event.as_deref().unwrap_or("message"),
                        "[DONE]".to_owned(),
                    );
                    continue;
                }

                let Ok(mut data) = serde_json::from_str::<Value>(&line) else {
                    saw_event = true;
                    yield event_with_metadata(
                        &frame,
                        frame.event.as_deref().unwrap_or("message"),
                        line,
                    );
                    continue;
                };
            let event_type = data
                .get("type")
                .and_then(Value::as_str)
                .map(ToOwned::to_owned);
            if let Some(usage) = data
                .get("message")
                .and_then(pricing::anthropic_usage_if_present)
                .or_else(|| pricing::anthropic_usage_if_present(&data))
            {
                stream_lifecycle.merge_usage(usage);
            }
            saw_event = true;
            if event_type.as_deref() == Some("message_stop")
                || frame.event.as_deref() == Some("message_stop")
            {
                saw_message_stop = true;
                stream_lifecycle.mark_completed();
            }
            let index = data
                .get("index")
                .and_then(Value::as_u64)
                .map(|value| value as usize);

            if event_type.as_deref() == Some("content_block_start")
                && let Some(index) = index
                && let Some(block_type) = data
                    .get("content_block")
                    .and_then(|block| block.get("type"))
                    .and_then(Value::as_str)
            {
                block_types.insert(index, block_type.to_owned());
                if block_type == "tool_use" {
                    tool_call_count = tool_call_count.saturating_add(1);
                    stream_lifecycle.observe_response_fragment(
                        tool_call_count,
                        text_present,
                        None,
                    );
                }
            }

            if event_type.as_deref() == Some("content_block_delta")
                && data
                    .get("delta")
                    .and_then(|delta| delta.get("type"))
                    .and_then(Value::as_str)
                    == Some("text_delta")
                && data
                    .get("delta")
                    .and_then(|delta| delta.get("text"))
                    .and_then(Value::as_str)
                    .is_some_and(|text| !text.is_empty())
            {
                text_present = true;
                stream_lifecycle.observe_response_fragment(tool_call_count, true, None);
            }

            if event_type.as_deref() == Some("message_delta") {
                stream_lifecycle.observe_response_fragment(
                    tool_call_count,
                    text_present,
                    data.get("delta")
                        .and_then(|delta| delta.get("stop_reason"))
                        .and_then(Value::as_str),
                );
            }

            if deduplicate_stream_text
                && event_type.as_deref() == Some("content_block_delta")
                && let Some(index) = index
                && block_types.get(&index).is_some_and(|block_type| block_type == "text")
                && let Some(delta) = data.get_mut("delta").and_then(Value::as_object_mut)
                && delta.get("type").and_then(Value::as_str) == Some("text_delta")
                && let Some(text) = delta.get("text").and_then(Value::as_str)
            {
                let seen = text_seen.entry(index).or_default();
                let text = text_delta(seen, text, true);
                if text.is_empty() {
                    continue;
                }
                delta.insert("text".to_owned(), Value::String(text));
            }

            if event_type.as_deref() == Some("content_block_stop")
                && let Some(index) = index
            {
                block_types.remove(&index);
                text_seen.remove(&index);
            }

            let event_name = frame
                .event
                .as_deref()
                .or(event_type.as_deref())
                .unwrap_or("message")
                .to_owned();
            yield event_with_metadata(&frame, &event_name, serde_json::to_string(&data)?);
            if saw_message_stop {
                return;
            }
            }
        }

        if !saw_event || !saw_message_stop {
            let app_error = AppError::UpstreamProtocol(
                "Anthropic stream ended without a message_stop event".to_owned(),
            );
            stream_lifecycle.mark_failed(app_error.to_string());
            yield anthropic_error_event(&app_error)?;
        }
    }
}

fn event_with_metadata(frame: &SseFrame, event_name: &str, data: String) -> Event {
    let mut event = Event::default().event(event_name).data(data);
    if let Some(id) = &frame.id {
        event = event.id(id.clone());
    }
    if let Some(retry) = frame.retry {
        event = event.retry(retry);
    }
    for comment in &frame.comments {
        event = event.comment(comment.clone());
    }
    event
}

#[cfg(test)]
mod tests {
    use futures_util::{StreamExt, stream};

    use super::*;

    fn frame(event: &str, data: &str) -> SseFrame {
        SseFrame {
            event: Some(event.to_owned()),
            id: None,
            retry: None,
            comments: Vec::new(),
            data: data.to_owned(),
        }
    }

    #[test]
    fn deepseek_openai_bridge_disables_default_thinking() {
        for mut body in [
            serde_json::json!({}),
            serde_json::json!({ "tool_choice": { "type": "auto" } }),
            serde_json::json!({ "tool_choice": { "type": "any" } }),
            serde_json::json!({ "tool_choice": { "type": "tool" } }),
        ] {
            apply_provider_request_compatibility("deepseek", &mut body);
            assert_eq!(body["thinking"]["type"], "disabled");
        }

        let mut anthropic = serde_json::json!({ "tool_choice": { "type": "tool" } });
        apply_provider_request_compatibility("anthropic", &mut anthropic);
        assert!(anthropic.get("thinking").is_none());
    }

    #[tokio::test]
    async fn buffered_tool_stream_rejects_undeclared_name_before_replay() {
        let frames: SseFrameStream = Box::pin(stream::iter(vec![
            Ok(frame("content_block_start", r#"{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"toolu_1","name":"delete_file","input":{}}}"#)),
            Ok(frame("content_block_delta", r#"{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"path\":\"secret\"}"}}"#)),
            Ok(frame("message_stop", r#"{"type":"message_stop"}"#)),
        ]));
        let policy = ToolResponsePolicy::from_outbound_body_with_mode(
            ToolProtocol::Anthropic,
            &json!({"tools": [{"name": "read_file"}]}),
            crate::config::ToolValidationMode::CorrectOnce,
            crate::config::ToolValidationMode::CorrectOnce,
        )
        .unwrap();

        let error = collect_and_validate_anthropic_tool_stream(frames, &policy)
            .await
            .unwrap_err();
        assert!(matches!(error, AppError::UndeclaredToolCall { .. }));
        assert!(!error.to_string().contains("secret"));
    }

    #[tokio::test]
    async fn native_stream_stops_immediately_after_message_stop() {
        let frames: SseFrameStream = Box::pin(stream::iter(vec![
            Ok(frame("message_stop", r#"{"type":"message_stop"}"#)),
            Err(AppError::Transport(
                "must not be observed after terminal event".to_owned(),
            )),
        ]));
        let lifecycle = StreamLifecycle::new();
        let mut events = Box::pin(normalize_anthropic_stream(frames, false, lifecycle.clone()));

        assert!(events.next().await.is_some_and(|event| event.is_ok()));
        assert!(events.next().await.is_none());
        assert_eq!(
            lifecycle.state(),
            crate::stream_lifecycle::UpstreamStreamState::Completed
        );
    }
}
