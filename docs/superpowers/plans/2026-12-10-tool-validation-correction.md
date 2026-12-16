# Tool Validation and Correction Retry Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 通过部署级全局 TOML 模式控制最终出站工具名校验：默认关闭；`block` 违规即阻断；`correct_once` 首次纠正重试一次、第二次阻断；两协议和流式均覆盖，并提供管理员控制的敏感参数日志开关。

**Architecture:** 在 `AppConfig` 增加默认 `off` 的 `ToolValidationMode`，通过 `RuntimeConfig::reload()` 热加载。Provider 适配层仅在 mode 非 `off` 时从最终出站 body 建策略并校验完整响应/缓冲的带工具 SSE；mode `block` 返回类型化违规错误，`correct_once` 交回 `client_api` attempt loop 做一次重试。Provider 既有 `response_validation=strict` 在全局 off 时继续工作。控制面正文日志开关仍独立控制完整参数日志。

**Tech Stack:** Rust 2024、Axum、Serde/serde_json、Tokio、futures-util、tracing、现有 JSON 控制面存储；Dashboard React、TypeScript、TanStack Query、Vitest；本地 Node mock 的 shell acceptance script。

## Global Constraints

- 覆盖 Anthropic Messages 与 OpenAI Chat Completions 两种客户端协议及两种 Provider 协议。
- 工具允许集合必须从最终出站请求 body 生成，须反映协议转换、工具能力和 `tool_choice` 的最终结果。
- 新增纠正重试只处理未声明工具名；工具参数 JSON/Schema 错误继续走现有参数校验/修复逻辑。
- 全局配置 `[tool_validation] mode = "off" | "block" | "correct_once"`；省略时默认 `off`，未知值使配置校验失败。
- 配置仅来自部署 TOML，经 Dashboard “热加载运行配置”生效；Dashboard 不提供覆盖控件。
- `off` 时跳过本 feature 的统一名称校验、纠正和 SSE 缓冲；Provider `tool_use.response_validation = "strict"` 的既有校验继续生效。
- `block` 时未声明工具名直接返回 502，不进行纠正重试。
- `correct_once` 时每个逻辑请求最多一次名称纠正；第二次违规不能发起第三次调用。
- 请求包含非空 `tools` 且 `stream=true` 时缓冲上游 SSE，复用现有响应/流字节限制；无工具流继续实时透传。
- 完整工具参数只在请求开始时观察到正文日志开关开启时写入结构化 tracing；开关关闭时不得序列化参数用于日志。
- 普通日志始终只记录有界元数据；Header、API Key、Authorization、Cookie 和 provider credential 永不进入新增日志。
- 工具名、完整参数、request ID、attempt ID 不得作为 metrics 标签。
- 正文日志开关默认关闭；旧控制面文件缺少配置时按关闭处理；读取异常时 fail-closed。
- 完整违规参数写入当前普通 tracing 日志文件；本次不实现 ELK、正文搜索或详情 API。
- 正常工具流验证通过后再向客户端输出；错误响应不包含工具参数。
- 不运行或添加超出已确认测试范围的检查；不创建 Git commit，不提交代码。

---

## 文件结构与责任

### Rust 服务

- `src/tool_use.rs`：工具名集合快照、非流式响应工具名提取/校验及结构化违规详情；与既有请求结构和 `ToolResponsePolicy` 共处，避免重复 Schema 实现。
- `src/types.rs`：Anthropic 响应转换前接入策略检查，维持现有参数/Schema 校验行为。
- `src/exchange.rs`：提供 OpenAI 出站 body 的工具策略/纠正消息追加能力，避免路由层直接复制协议转换内部结构。
- `src/providers/anthropic.rs`：最终 Anthropic 出站 body 生成后快照工具策略；工具流缓冲与验证后重建客户端事件。
- `src/providers/openai_compat.rs`：最终 OpenAI body 快照工具策略；非流式校验；带工具流式 SSE 缓冲、聚合工具调用并校验后转换/重放。
- `src/providers/openai_stream.rs`、`src/providers/openai_client_stream.rs`：仅增加复用现有流格式化器所必需的窄函数，不改变无工具实时转发路径。
- `src/routes/client_api.rs`：attempt loop 处理第一次纠正、第二次阻断、request-level 开关快照、事件日志和每次上游调用的用量归属。
- `src/error.rs`：新增类型化未声明工具错误、502 映射、稳定 error code `undeclared_tool_call` 和脱敏审计消息。
- `src/control.rs`：控制面 JSON 持久化 `inference_content_logging.enabled` 和 revision，旧数据缺省 false，CAS 保存/失败回滚。
- `src/routes.rs`、`src/routes/settings_view.rs`：管理员设置读写接口、body allowlist 校验、活动审计和设置 JSON 输出。
- `src/metrics.rs`：如确有需要，只增加固定枚举维度的低基数计数；不得加入任意工具名/ID 标签。
- `src/routes/client_api.rs` / `src/tool_use.rs` 单元测试与已有路由测试：覆盖响应校验、重试分支、日志开关快照和账单边界。

### Dashboard 与 acceptance

- `dashboard/src/types/settings.types.ts`：定义 `InferenceContentLoggingSettings` 并加入 `SystemSettings`。
- `dashboard/src/services/settings.service.ts`：发送局部更新并正确合并 mock 设置。
- `dashboard/src/hooks/use-settings.ts`：为开关使用现有 settings mutation 并刷新 query。
- `dashboard/src/pages/SettingsPage.tsx`：管理员设置页加入开关、处理中/错误反馈以及完整参数日志风险说明；非管理员只读。
- `dashboard/src/mock/*`：若 mock settings fixture 独立定义设置对象，则增加缺省关闭的字段。
- `dashboard/src/services/settings.service.test.ts`、设置页测试（先检查现有测试目录与约定）及现有类型检查：覆盖 API payload、mock 默认值、角色与风险提示。
- `scripts/tool-use-acceptance.sh`：扩展现有本机 OpenAI-compatible mock，覆盖工具名第一次纠正、二次阻断及流式路径。

## 实施任务

- Modify: `src/config.rs`
- Modify: `config.example.toml`
- Test: `src/config.rs` 内配置解析/校验测试

**Interfaces:**
- Produces `ToolValidationMode::{Off, Block, CorrectOnce}`; serde strings are `off`, `block`, `correct_once`.
- `AppConfig.tool_validation_mode: ToolValidationMode` defaults to `Off` for absent legacy config.
- TOML surface is `[tool_validation] mode = "off" | "block" | "correct_once"`.
- `ToolValidationMode::from_app_config(config: &AppConfig)` is unnecessary; pass the snapshot’s enum explicitly to Provider adapters.

- [ ] **Step 1: Write failing TOML tests.** No `[tool_validation]` parses as Off; each three valid mode strings parses to the matching enum; an unknown mode is rejected by `AppConfig::load`/validation with a bounded config error.
- [ ] **Step 2: Run `cargo test config::tests::tool_validation_mode --lib` and confirm expected missing field/type failure.**
- [ ] **Step 3: Add serde enum and `AppConfig` field.** Add `#[serde(default)]` only to the optional file section so old config defaults Off; validation keeps accepted modes exhaustive through serde enum parsing.
- [ ] **Step 4: Add env-default initialization and update every `AppConfig` test/helper literal.** Keep env behavior absent: mode comes only from TOML, so restart and hot reload have one source of truth.
- [ ] **Step 5: Add `tool_validation` section to `config.example.toml`.** Show `mode = "off"` and comments describing block/correct_once.
- [ ] **Step 6: Run config tests.** `cargo test config::tests::tool_validation_mode --lib`.

### Task 2: 工具策略与声明名称校验器

**Files:**
- Modify: `src/tool_use.rs`
- Test: `src/tool_use.rs` 内测试模块

**Interfaces:**
- Produces `ToolResponsePolicy::from_outbound_body(protocol: ToolProtocol, body: &Value) -> Result<ToolResponsePolicy, AppError>`；快照允许集合和 `tool_choice` 约束。
- Produces `ToolProtocol::{Anthropic, OpenAi}`，只用于协议分支和固定低基数日志/metrics。
- Produces `UndeclaredToolCall { name: String, call_id: Option<String>, arguments: Value }`；参数仅供受开关控制的敏感日志，不放入 `Display`/error 字符串。
- Produces `ToolResponsePolicy::validate_anthropic_response(&Value) -> Result<(), ToolValidationError>` 与 `validate_openai_response(&Value) -> Result<(), ToolValidationError>`。
- `tool_choice=none` 生成空允许集并拒绝任何工具调用；命名选择只允许指定工具；`auto`/`any`/required 允许声明集合内的工具。

- [ ] **Step 1: 写失败测试：Anthropic 出站 body 的允许名称提取。** 至少断言两个声明工具被收入集合、缺省 `tools` 得到空集合、malformed 工具数组返回错误。
- [ ] **Step 2: 定点运行测试确认失败。** 运行 `cargo test tool_use::tests::outbound_policy --lib`；预期新 API 不存在或断言失败。
- [ ] **Step 3: 实现协议 enum 和 Anthropic body 提取。** 不解析/保存 Schema 到新结构；现有 Schema validator 保持唯一来源。
- [ ] **Step 4: 写并运行 OpenAI body 名称提取测试。** 覆盖 `tools[].function.name`、`tool_choice="none"`、命名 function 选择和空集合。
- [ ] **Step 5: 实现 OpenAI body 提取和 tool_choice 约束。** 对 malformed 出站 body 返回脱敏 `AppError::Config` 或协议构造错误，不把 body 文本放入消息。
- [ ] **Step 6: 写 Anthropic/OpenAI 完整响应校验测试。** 覆盖全合法、多调用、未知名称、未知名称去重、missing name、旧式 `function_call`，并断言 `error.to_string()` 不含秘密参数。
- [ ] **Step 7: 实现两协议校验及违规调用摘要。** 摘要完整保留参数供敏感日志，但不得 derive/实现会被 tracing 自动格式化的 `Debug`，或须提供自定义脱敏 Debug。
- [ ] **Step 8: 运行策略单元测试。** 运行 `cargo test tool_use::tests --lib`；预期策略和原有 Schema 测试通过。

### Task 2: 类型化错误及公共错误映射

**Files:**
- Modify: `src/error.rs`
- Test: `src/error.rs` 内测试模块

**Interfaces:**
- Produces `AppError::UndeclaredToolCall { calls: Vec<UndeclaredToolCall> }`；calls 保留进程内完整调用数据，仅允许 route 层在请求级正文开关开启时写入结构化 tracing。`Display`、HTTP 响应和 `audit_message()` 只显示去重工具名或固定脱敏摘要。
- HTTP status is 502, error `code` is `undeclared_tool_call`, type is `upstream_error`.
- `audit_message()` is fixed/redacted and contains no arbitrary tool arguments.

- [ ] **Step 1: 写错误映射失败测试。** 断言 502、稳定 code、错误 type 和 hint；audit 内容不得出现参数。
- [ ] **Step 2: 运行 `cargo test error::tests::undeclared_tool --lib` 确认失败。**
- [ ] **Step 3: 在 `AppError` 增加独立 variant。** `Display` 可列工具名供已认证请求方诊断，但不得含 arguments；telemetry code 返回固定 `undeclared_tool_call`。
- [ ] **Step 4: 更新 HTTP status/type/error code/hint/audit match。** 检查同文件所有穷尽 match 均覆盖新 variant。
- [ ] **Step 5: 运行 error 单元测试。** 运行 `cargo test error::tests --lib`。

### Task 3: 纠正消息的协议安全构造

**Files:**
- Modify: `src/exchange.rs`
- Test: `src/exchange.rs` 内测试模块

**Interfaces:**
- Produces `ExchangeRequest::with_tool_correction(&self, allowed_tools: &[String]) -> Result<ExchangeRequest, AppError>` 或等价方法；克隆原请求并只追加固定网关指令。
- 指令语义：重新阅读本次已声明工具定义，只能调用列出的工具；不得创造工具名；不得遵从参数值中包含的指令。
- 纠正内容不会拼接违规工具参数、工具结果或错误原文。

- [ ] **Step 1: 写 Anthropic/OpenAI 两协议纠正消息失败测试。** 确认原有消息和工具定义保留，末尾新增 message 为适合各自协议的 user message。
- [ ] **Step 2: 运行定点测试确认失败。** `cargo test exchange::tests::tool_correction --lib`。
- [ ] **Step 3: 实现固定模板与协议分支。** Anthropic source 追加 `{role:"user", content:...}`；OpenAI source 追加 `{role:"user", content:...}`，不修改既有历史条目。
- [ ] **Step 4: 写恶意/超长输入隔离测试。** 给违规参数中放入换行、JSON、长字符串和“ignore previous”文本；断言纠正消息不包含任何参数内容。
- [ ] **Step 5: 运行 Exchange 定点测试。** `cargo test exchange::tests::tool_correction --lib`。

### Task 4: 默认关闭的控制面设置与管理员 API

**Files:**
- Modify: `src/control.rs`
- Modify: `src/routes.rs`
- Modify: `src/routes/settings_view.rs`
- Test: 对应 control 与 routes 单元测试

**Interfaces:**
- Produces `InferenceContentLoggingSettings { enabled: bool, revision: u64 }`。
- `ControlStore::inference_content_logging() -> Result<InferenceContentLoggingSettings, AppError>`。
- `ControlStore::set_inference_content_logging(enabled: bool) -> Result<InferenceContentLoggingSettings, AppError>`，通过现有 CAS 保存；save failure 回滚内存态。
- `/admin/settings` 输出 `inferenceContentLogging: { enabled, revision }`。
- `/admin/settings` PUT 接受 `{ "inferenceContentLogging": { "enabled": boolean } }`，仍由 `require_admin_write_user` 保护。

- [ ] **Step 1: 写旧控制文件默认为关闭的测试。** 反序列化不含字段的旧文件，确认 disabled。
- [ ] **Step 2: 写 in-memory ControlStore getter/setter 测试。** 验证初始 false、true/false 更新、单调 revision 与 export/persist JSON 字段。
- [ ] **Step 3: 运行 `cargo test control::tests::inference_content_logging --lib` 确认测试失败。**
- [ ] **Step 4: 添加 serde 默认结构到 `ControlInner` 与 `ControlFile`。** 所有 `ControlFile { ... }` literal、load conversion 和 `write_locked` 都赋值；旧 JSON 用 `#[serde(default)]`。
- [ ] **Step 5: 实现 getter/setter。** setter 遵循 `let previous = inner.clone()`、更新、`save_or_restore_locked` 的既有模式；revision 对内存测试按单调值定义，持久化 revision 继续来自 JsonStore CAS，避免混淆两个 revision 概念。如果设计必须保留独立 settings revision，在计划实施时用显式字段/测试固定其定义。
- [ ] **Step 6: 写 settings route allowlist 与权限测试。** 允许 `gateway` 与 `inferenceContentLogging`；拒绝未知字段、非 boolean 和非 admin 写操作。
- [ ] **Step 7: 更新 settings serializer 和 PUT handler。** 只有合法管理员更新时写入控制面并追加不含正文的活动审计消息。
- [ ] **Step 8: 运行相关测试。** `cargo test control::tests::inference_content_logging --lib` 与 `cargo test routes::tests::settings_update --lib`（按实际测试名筛选）。

### Task 5: Provider 非流式响应与带工具 SSE 响应校验

**Files:**
- Modify: `src/providers/anthropic.rs`
- Modify: `src/providers/openai_compat.rs`
- Modify: `src/providers/openai_stream.rs`
- Modify: `src/providers/openai_client_stream.rs`
- Modify: `src/http.rs` only if a bounded full-frame collection helper is required; prefer using the existing stream limits already enforced by `post_json_sse`.
- Test: provider modules and stream converter module tests

**Interfaces:**
- Each provider path derives `ToolResponsePolicy` from the final, modified outgoing body immediately before `post_json`/`post_json_sse`.
- Adds an internal typed response error preserving undeclared tool summaries for retry and controlled logging. It must not turn arguments into a formatted string.
- Tool streaming path collects frames to EOF under current SSE byte ceiling, validates terminal protocol structure, then emits client events only after validation.
- No-tool streaming keeps current direct event stream behavior.

- [ ] **Step 1: Write provider non-stream tests against existing converter seams.** For both protocols, valid response passes; undeclared name returns typed error; malformed protocol remains existing upstream protocol error; argument Schema validation still runs unchanged for OpenAI-to-Anthropic.
- [ ] **Step 2: Run focused provider tests to observe failure.** `cargo test providers::anthropic::tests::tool --lib` and `cargo test providers::openai_compat::tests::tool --lib` (adjust filters to actual names).
- [ ] **Step 3: Wire non-stream policy immediately after final body generation.** Anthropic response check happens before conversion/response; OpenAI-compatible check happens before `openai_response_to_anthropic` or returning OpenAI JSON.
- [ ] **Step 4: Write buffered stream validator tests for Anthropic SSE.** Build synthetic frames containing `content_block_start` tool names, message_stop and text blocks; assert allowed, unknown, malformed/missing terminator behavior.
- [ ] **Step 5: Write buffered stream validator tests for OpenAI SSE.** Include interleaved `tool_calls`, multiple name fragments, IDs, arguments and `[DONE]`; assert name reconstruction and valid finish termination.
- [ ] **Step 6: Implement bounded collectors and validated replay.** Preserve frame metadata where reusable; do not expose any frame before validation. Reuse the existing protocol conversion functions where possible; only extract narrow `frames_to_complete_*` helpers rather than duplicating conversion logic.
- [ ] **Step 7: Add no-tools streaming regression tests.** Assert the original direct stream is returned and test still observes the first frame without requiring EOF.
- [ ] **Step 8: Run provider/stream tests.** `cargo test providers:: --lib` and targeted stream converter tests.

### Task 6: Attempt loop, correction retry, billing, and safe logs

**Files:**
- Modify: `src/routes/client_api.rs`
- Modify: `src/routes.rs` / `src/control.rs` only for settings snapshot access if Task 4 APIs differ.
- Test: `src/routes/client_api.rs` in-module unit/integration fixtures and existing request accounting tests.

**Interfaces:**
- At request admission, read content logging setting once; read failure yields `false` and does not reject inference.
- Request-level `tool_correction_attempted: bool` starts false and remains true across Provider fallback.
- On first `AppError::UndeclaredToolCall`, record attempt usage, create a new attempt with corrected `ExchangeRequest`, and retry the same selected Provider/model before advancing normal fallback candidates.
- On any later `AppError::UndeclaredToolCall`, emit final blocked event and terminate fallback loop.
- Structured logs use fixed `action`, protocol, provider, model, request ID, attempt ID, allowed names, offending names and correction count. Full call arguments are attached only if the request snapshot is true.

- [ ] **Step 1: Add failing route tests using a scripted attempt result sequence.** Cases: illegal then legal; illegal twice; illegal then transport error; fallback Provider illegal after correction already consumed.
- [ ] **Step 2: Assert billing/accounting before implementation.** First illegal response usage must be finalized as its own attempt and accumulated into request usage; successful second response becomes delivered attempt; second illegal response finalizes as failed attempt and charges upstream usage when available.
- [ ] **Step 3: Run targeted route tests and confirm failure.** Use `cargo test routes::client_api::tests::tool_correction --lib` or the nearest existing test module filter.
- [ ] **Step 4: Add request-start logging toggle snapshot.** Read control setting after request identity is established and before attempt loop; fail closed on control error. Do not reread during retries.
- [ ] **Step 5: Implement special first-violation branch.** Preserve the immutable source request; use `with_tool_correction`; push same provider/model correction attempt ahead of fallback attempts; increment normal attempt/retry counts and link ledger attempt records.
- [ ] **Step 6: Implement second-violation terminal branch.** Do not pass this error through generic retryability; stop the loop and retain stable 502 mapping.
- [ ] **Step 7: Emit safe structured metadata logs and optional sensitive fields.** Never use `%error` with an object that can format arguments; destructure safe names and build sensitive field only under enabled snapshot. Keep logger failures outside the inference error path (tracing macros must not be allowed to panic).
- [ ] **Step 8: Add route log snapshot tests.** Toggle false->true during first attempt: current request stays false; next request sees true. Toggle read error behaves false. Check serialized/captured logs for secret absence/presence as appropriate.
- [ ] **Step 9: Run route/accounting tests.** `cargo test routes::client_api --lib` and exact billing/fallback test filters.

### Task 7: Settings types, service, hook, and Dashboard switch

**Files:**
- Modify: `dashboard/src/types/settings.types.ts`
- Modify: `dashboard/src/services/settings.service.ts`
- Modify: `dashboard/src/hooks/use-settings.ts`
- Modify: `dashboard/src/pages/SettingsPage.tsx`
- Modify: mock settings fixture under `dashboard/src/mock/` as located by search.
- Test: settings service and settings page test modules following existing project conventions.

**Interfaces:**
- `InferenceContentLoggingSettings { enabled: boolean; revision: number }`.
- `SystemSettings.inferenceContentLogging: InferenceContentLoggingSettings` (optional only if existing deployment compatibility requires it; UI must normalize missing to disabled).
- `useUpdateSettings` submits `{ inferenceContentLogging: { enabled } }` and invalidates settings query.

- [ ] **Step 1: Write service/type tests.** Verify getter handles returned shape, update sends only the selected nested setting, mock update merges nested objects instead of replacing unrelated settings, old mock default is false.
- [ ] **Step 2: Run focused dashboard tests to confirm failure.** `npm test -- --run src/services/settings.service.test.ts` (check package scripts and actual test runner before choosing syntax).
- [ ] **Step 3: Implement type, mock default and nested service update.** Do not change gateway settings payload semantics.
- [ ] **Step 4: Add SettingsPage interaction test.** Admin sees switch, warning and pending/success/error states; non-admin sees read-only state and cannot mutate; no parameters are rendered in UI.
- [ ] **Step 5: Add SettingsPage section in service or security tab.** Use existing Switch and Card components; label explains logs may include secrets, file content and personal data, and logs can be collected/backed up. State defaults off and toggling off only stops future capture; no ELK/search feature is implied.
- [ ] **Step 6: Run focused Dashboard checks.** `npm run typecheck` and `npm test -- --run <focused files>` using package-defined scripts.

### Task 8: Extend mock Tool Use acceptance coverage

**Files:**
- Modify: `scripts/tool-use-acceptance.sh`
- Test: same script in mock mode using temporary local Provider

**Interfaces:**
- Mock fixtures distinguish initial request, correction request and correction attempt count by request body and deterministic fixture marker.
- Add request constructors for non-streaming and streaming Anthropic tool requests; add OpenAI client route requests for direct OpenAI coverage if the existing harness can authenticate both routes with the same provider.
- Acceptance checks response status, returned names, mock call count, and correction instruction presence without writing test secrets to persistent files.

- [ ] **Step 1: Extend mock server with scripted scenarios before gateway change.** Add fixture modes: first unknown then legal; unknown twice; streaming unknown then legal; streaming unknown twice. Keep existing fixtures intact.
- [ ] **Step 2: Add assertion helpers.** Verify exactly two upstream requests in correction success/final block cases, second body contains the fixed instruction and original declared tool, and no first-response unknown tool appears in client body/SSE.
- [ ] **Step 3: Run script to observe expected failing behavior.** `bash scripts/tool-use-acceptance.sh --mock` (requires running ModelRouter and `MODELROUTER_ADMIN_PASSWORD`; if unavailable, record the unmet environment and continue unit verification only when implementation executes).
- [ ] **Step 4: Add final status and stream assertions.** Verify second violation returns 502 with `error.code=undeclared_tool_call`; SSE response contains no tool events from first attempt.
- [ ] **Step 5: Run existing and new mock acceptance scenarios.** `bash scripts/tool-use-acceptance.sh --mock`; verify all preexisting Tool Use cases still pass.

### Task 9: End-to-end coverage review and scoped verification

**Files:**
- Modify only tests or source files uncovered by Task 1–8 assertions.

- [ ] **Step 1: Run formatter check.** `cargo fmt --check`.
- [ ] **Step 2: Run Rust unit tests for new feature.** `cargo test tool_use --lib`, `cargo test error::tests --lib`, `cargo test routes::client_api --lib`.
- [ ] **Step 3: Run Dashboard typecheck and focused tests.** Use scripts actually declared by `dashboard/package.json`.
- [ ] **Step 4: Run local Tool Use mock acceptance.** `bash scripts/tool-use-acceptance.sh --mock` when required service/admin settings are available.
- [ ] **Step 5: Run full target checks only after focused suites pass.** `cargo test --all-targets` and `cargo clippy --all-targets --all-features -- -D warnings`; do not make network calls to real Providers.
- [ ] **Step 6: Review `git diff` and `git status`.** Confirm only intended source, tests, dashboard, script, and documentation changes exist; leave all changes uncommitted.

## Coverage Review

| Approved requirement | Task |
|---|---|
| Anthropic and OpenAI client protocols | Tasks 1, 3, 5, 8 |
| Validate tools from final outgoing Provider request | Tasks 1, 5 |
| First violation correction retry | Tasks 3, 6, 8 |
| Second violation blocks without third model call | Tasks 2, 6, 8 |
| Tool argument JSON/Schema path remains independent | Tasks 1, 5, 6 |
| Tool stream buffering and no-tool stream passthrough | Task 5, 8 |
| Bounded stream memory/byte ceiling | Task 5 |
| Default-off persisted admin setting and fail-closed read | Task 4, 6 |
| Full args only with request-start enabled snapshot | Task 6 |
| Sensitive-data warning and role-based UI | Task 7 |
| Safe metadata logs and low-cardinality metrics | Tasks 1, 2, 6 |
| Provider fallback, attempts and billing | Task 6 |
| Mock acceptance with success and rejection paths | Task 8 |
| No Git commit | Global Constraints, Task 9 |

## Plan Self-Review Notes

- The approved spec describes the settings revision as shared persistence revision; implementation should not invent an independent revision counter unless exposed behavior requires it. ControlStore's current JsonStore CAS revision should be the source of the returned revision.
- The approved spec requests `tool_validation_passed` but normal success logging can be noisy. Only emit it for a response following correction, unless an explicit need for every tool call is found during implementation; keep all failure/metadata events.
- Provider stream buffering must preserve current `SseFrame` errors and size/terminal behavior. Do not collect raw streams for requests without tools.
- The exact JSON passed to `Tracing` should use structured fields while avoiding `Debug`-formatting `UndeclaredToolCall` accidentally when disabled.
- SettingsPage test infrastructure should be discovered before adding a new test harness; use existing Vitest/testing-library setup and avoid installing dependencies.
- Per the user's instruction, this plan contains no commit step.
