# 模型工具调用校验与纠正重试设计

## 背景与目标

ModelRouter 当前已经校验客户端请求中的 Anthropic 工具定义、`tool_choice`、工具消息引用以及 OpenAI-compatible Provider 返回的工具参数和 JSON Schema。但对于模型返回的工具名，功能需要进一步明确并统一：模型只能调用本次实际发送给底层模型的 `tools` 中声明的工具。

本 feature 的目标是：

1. 覆盖 Anthropic Messages 与 OpenAI Chat Completions 两种客户端协议。
2. 新增部署级全局配置 `[tool_validation] mode = "off" | "block" | "correct_once"`，缺省为 `off`，未知模式作为配置错误拒绝加载。
3. `off` 不执行本 feature 的统一未声明工具名校验、纠正重试或带工具 SSE 缓冲；既有 Provider `tool_use.response_validation = "strict"` 的行为保持不变。
4. `block` 在每次真正发送给底层 Provider 前根据最终出站请求建立允许集合，并在响应中发现未声明工具时阻断，不重试。
5. `correct_once` 同样校验；首次违规时记录日志并向同一 Provider/model 发起一次带纠正指令的重试，第二次仍违规时阻断。
6. `stream=true`、请求包含工具且 mode 非 `off` 时，先完整缓冲并校验上游 SSE，再向客户端输出。
7. 普通日志始终记录低基数结构化元数据；完整违规工具参数仅在管理员开启推理正文日志开关时写入当前普通日志文件。
8. mode 由 `config.toml` 配置，通过现有 Dashboard “热加载运行配置”生效；只读设置页展示当前值，不允许 Dashboard 覆盖部署配置。
9. 不改变现有账单、Provider fallback、参数 Schema 修复和流生命周期语义之外的既有行为。

本次不实施 Elasticsearch、Logstash、正文搜索、详情页或完整正文日志管线；只接入正文日志开关的最小运行时能力，为敏感参数日志提供明确控制点。

## 已确认的产品规则

### 校验模式与配置

在 `config.toml` 顶层增加部署级模式：

```toml
[tool_validation]
mode = "off" # off | block | correct_once
```

- `mode` 缺省为 `off`，兼容旧配置；仅接受 `off`、`block`、`correct_once`，其它值使配置校验失败。
- 设置通过现有 Dashboard “热加载运行配置”重新加载；设置页只展示当前模式，不提供运行时覆盖。
- `off` 时本 feature 不执行统一工具名校验/纠正，不缓冲带工具 SSE；Provider 既有 `tool_use.response_validation = "strict"` 名称与参数校验照常执行。
- `block` 时从每次最终出站 request body 生成允许工具集合，响应出现未声明工具立即阻断，不纠正重试。
- `correct_once` 时执行同一校验；首次违规进行一次纠正重试，第二次违规阻断。
- 不同于敏感正文开关，该模式不改变普通日志的脱敏边界；完整参数仍只受 `inferenceContentLogging.enabled` 控制。

### 校验范围

- Anthropic `/v1/messages` 与 OpenAI `/v1/chat/completions` 均覆盖。
- 当全局模式不是 `off` 时，校验以最终出站请求为准；当 mode 为 `off` 时只保留 Provider 原有 strict 行为。
- 没有非空工具声明的请求不触发新的统一校验；`tool_choice=none` 且请求带工具时拒绝任何响应工具调用。
- 现有客户端输入校验、工具参数 JSON 校验和 JSON Schema 校验继续保留。

### 违规行为

- 首次返回未声明工具：不向客户端交付该响应；记录违规事件；创建一次新的 Provider attempt；向同一 Provider/model 追加纠正指令并重试。
- 第二次仍返回未声明工具：不再发起第三次调用；记录最终阻断事件；返回 HTTP 502，稳定错误码为 `undeclared_tool_call`。
- 错误响应最多包含违规工具名和稳定错误信息，不包含工具参数。
- 新增纠正重试只处理“工具名称未声明”；参数不是 JSON 对象、JSON Schema 不匹配等情况继续走现有 `repair_invalid_arguments` 路径，不与本 feature 混用。
- 日志写入失败不得改变推理响应、重试和账单结果。

### 流式规则

- `stream=true` 且出站请求包含非空 `tools` 时，完整读取上游 SSE 后再校验和交付。
- 首次流式违规响应不会向客户端发送任何事件；纠正重试成功后只输出第二次合法响应。
- 第二次流式响应仍违规时返回 502，不向客户端交付违规事件。
- 上游 SSE 继续使用现有行、事件、单流字节上限；超限时按现有传输/协议错误处理，禁止无界缓冲。
- 不包含工具的流式请求继续使用原有实时透传路径。

### 日志规则

无论正文开关状态，都记录结构化违规元数据：

- `request_id`
- `attempt_id`
- 客户端协议
- Provider 与上游模型
- `correction_attempt`
- `undeclared_tool_names`
- `allowed_tool_names`
- 固定的 `action`

固定 action 包括：

- `retry_with_tool_correction`
- `blocked_after_tool_correction`
- `tool_validation_passed`

当 `inferenceContentLogging.enabled=true` 时，额外记录完整违规工具调用参数，包括名称、调用 ID 和参数对象；开关关闭时不得序列化或写入参数内容。

完整参数按用户确认写入当前普通日志文件，而不是当前尚未接通的加密 spool/ELK 管线。实现必须：

- 使用结构化字段，不把参数拼接进日志消息。
- 不记录请求 Header、API Key、Authorization、Cookie 或 Provider credential。
- 不把工具名、参数、request ID 放入 metrics 标签。
- 管理设置页面的开关描述必须提示：参数可能包含秘密、文件内容和个人数据，且普通日志文件可能被采集或备份。

## 架构

### 组件边界

#### 1. 工具策略快照

新增窄接口或模块函数，从最终出站 JSON body 提取：

- 出站协议。
- 是否包含可调用工具。
- 允许的工具名集合。
- 需要应用的工具选择约束，例如 `none` 或单工具限制。
- 当前是否为纠正重试。

策略应为不可变快照，由 Provider 请求发送和响应校验共同使用，避免发送的工具集合与校验集合不一致。

#### 2. 响应工具校验器

响应校验器按协议解析完整响应：

- Anthropic：检查响应 `content` 中所有 `tool_use.name`。
- OpenAI-compatible：检查 `choices[0].message.tool_calls[].function.name`，并兼容旧式 `function_call.name`。
- 流式 OpenAI-compatible：在 SSE 缓冲后，根据已聚合的工具调用状态检查名称。
- 流式 Anthropic：在 SSE 缓冲后，根据 `content_block_start` 中的 `tool_use` 名称检查。

校验器返回结构化结果，不直接决定重试或 HTTP 响应：

- 合法。
- 含未声明工具，附带去重后的工具调用摘要和违规名称。
- 协议/响应结构错误，继续使用现有 `AppError::UpstreamProtocol`。

校验器不得把参数内容放入普通错误字符串。

#### 3. Provider 发送边界

在 `src/providers/anthropic.rs` 与 `src/providers/openai_compat.rs` 的实际出站调用前：

1. 完成所有协议转换、模型替换、工具能力处理和兼容性修改。
2. 从最终 body 建立工具策略快照。
3. 非流式请求发送并解析完整 JSON，再执行工具名校验。
4. 带工具的流式请求发送并缓冲完整 SSE，再执行工具名校验。
5. 校验通过后，转换并交付原协议响应。
6. 校验失败返回类型化内部错误，交给路由层决定纠正重试或最终阻断。

不带工具的流式请求保留现有 `SseFrameStream` 实时路径。

#### 4. 路由层重试协调

`src/routes/client_api.rs` 的 attempt 循环负责：

- 识别未声明工具错误。
- 限制每个逻辑请求最多一次工具名称纠正。
- 为纠正 attempt 追加网关生成的 user 消息或等价协议安全指令。
- 保持原工具定义、历史消息和 Provider/model 不变。
- 统计第一次违规 attempt 的用量和耗时。
- 第二次违规时生成最终 502，不再触发第三次调用。

纠正提示必须是固定模板，只引用允许工具名，不包含来自违规工具参数的内容，并明确要求重新阅读已经声明的工具定义。

如果纠正 attempt 发生可重试的网络、429 或 5xx 错误，沿用既有 Provider fallback 规则；但工具名称纠正次数属于整个逻辑请求级别，不因 fallback 重置。后续 Provider 再返回未声明工具时直接阻断。

#### 5. 推理正文开关最小接入

在控制面持久化结构增加：

```json
{
  "inferenceContentLogging": {
    "enabled": false,
    "revision": 0
  }
}
```

要求：

- 旧控制面文件缺少字段时默认为关闭。
- 只有现有管理员写接口可以更新。
- 设置读取失败或字段无效时 fail-closed。
- 请求开始时读取一次并形成快照；同一请求的重试沿用该快照。
- `/admin/settings` 返回该设置，更新接口只接受明确的 `inferenceContentLogging.enabled` 字段以及现有可写字段。
- 本次不新增 ES、Logstash、搜索和正文详情 API。

## 数据流

### 非流式请求

```text
客户端请求
  -> 入口输入校验
  -> ExchangeRequest / 协议转换
  -> 路由选择与 attempt 建立
  -> 生成最终出站 body
  -> 建立工具策略快照
  -> Provider 调用
  -> 完整响应工具名校验
       -> 合法：转换并返回
       -> 首次未声明：记录 + 纠正 attempt
       -> 第二次未声明：记录 + 502
```

### 带工具的流式请求

```text
客户端请求 stream=true + tools
  -> 生成最终出站 body
  -> 建立工具策略快照
  -> 读取完整上游 SSE（受现有上限保护）
  -> 聚合并校验工具调用
       -> 合法：重放为客户端协议 SSE
       -> 首次未声明：丢弃本次缓冲 + 纠正 attempt
       -> 第二次未声明：丢弃本次缓冲 + 502
```

### 无工具的流式请求

保持当前实时 SSE 转发、取消传播、流生命周期和账单 finalizer，不引入新增缓冲。

## 错误处理

新增错误类别应具备：

- 稳定 telemetry code：`undeclared_tool_call`。
- HTTP status：502 Bad Gateway。
- 面向客户端的 bounded message：指出模型返回了未声明工具，必要时列出工具名。
- `audit_message()`：只保留“上游工具协议错误”的稳定摘要，不包含参数。
- 与现有 `is_retryable_message_error` 协调：首次违规由专门纠正分支处理；第二次违规不再触发通用重试。

以下情况不应被误判为未声明工具：

- 响应没有工具调用且正常结束。
- 工具调用名称合法但参数 JSON 或 Schema 错误。
- 上游返回协议不完整或 JSON/SSE 无法解析。
- 请求没有工具定义且模型返回普通文本。

## 日志与可观测性

使用现有 `tracing` 体系：

- 首次违规使用 `warn!`。
- 第二次违规使用 `error!`。
- 通过固定字段记录协议、Provider、模型、attempt、纠正次数、允许工具名和违规工具名。
- `tool_validation_passed` 只记录必要的元数据，避免每个合法工具调用产生过多日志；可限制为发生过纠正后的最终通过事件。
- 完整参数字段通过独立的敏感日志事件/字段生成，且只在请求开始时快照为开启时生成。
- metrics 只使用固定枚举：协议、action、纠正阶段和结果；不使用工具名、参数、用户标识和请求 ID。

## 测试设计

### 单元测试

覆盖：

- 从 Anthropic 出站 body 提取允许工具集合。
- 从 OpenAI-compatible 出站 body 提取允许工具集合。
- Anthropic `tool_use` 合法/未声明、多工具和重复违规名称。
- OpenAI `tool_calls` 合法/未声明及旧式 `function_call`。
- 没有工具、`tool_choice=none` 和单工具选择约束。
- 工具校验错误不包含参数内容。
- 纠正指令只包含允许工具名，不包含用户参数。
- 推理正文开关缺失默认为关闭、true/false 持久化和 revision 更新。
- 开关读取失败 fail-closed。

### Provider 与路由测试

覆盖：

- Anthropic 客户端到 Anthropic Provider。
- Anthropic 客户端到 OpenAI-compatible Provider。
- OpenAI 客户端到 OpenAI-compatible Provider。
- OpenAI 客户端到 Anthropic Provider。
- 合法响应保持现有转换结果。
- 第一次未声明工具不交付客户端，并创建纠正 attempt。
- 纠正请求包含固定提示、原工具定义和原消息历史。
- 第二次合法时只交付第二次响应。
- 第二次仍违规时不产生第三次调用，返回 502。
- Schema/参数错误仍走已有参数修复逻辑。
- Provider fallback 不重置工具纠正次数。

### 流式测试

使用 mock Provider 覆盖：

- 带 tools 的合法 SSE 先缓冲后正确输出。
- 第一次违规 SSE 不向客户端发送任何事件。
- 第一次违规、第二次合法时客户端只收到合法响应。
- 连续两次违规返回 502，无第三次调用。
- SSE 超过现有上限时明确失败且不无限缓冲。
- 无 tools 的 stream 仍保持实时透传。
- 客户端事件顺序、工具参数和终止事件保持协议有效。

### 日志测试

覆盖：

- 开关关闭：有违规元数据，无完整参数。
- 开关开启：包含完整违规调用参数。
- 参数包含换行、嵌套对象、数组和 Unicode 时仍保持结构化日志有效。
- 日志写入异常不改变重试、502 或成功响应。
- 凭证和 Header 不进入日志。
- 工具名、参数和请求 ID 不进入 metrics 标签。
- 最终阻断 action 为 `blocked_after_tool_correction`，只记录一次最终阻断。

### 集成验收

扩展 `scripts/tool-use-acceptance.sh` 的本地 mock 场景：

1. mock 第一次返回 `unknown_tool`，第二次返回已声明工具，验证最终成功。
2. mock 连续两次返回 `unknown_tool`，验证 HTTP 502。
3. 检查第二次请求包含纠正指令和原始工具定义。
4. 对非流式与流式分别验证。
5. 检查请求计数最多为两次。
6. 保持现有合法工具、并行工具、工具结果续接和 Schema 校验验收通过。

验证命令：

```bash
cargo fmt --check
cargo test tool_use --lib
cargo test routes::client_api --lib
cargo test --all-targets
cargo clippy --all-targets --all-features -- -D warnings
bash scripts/tool-use-acceptance.sh --mock
```

如果命令受到本地数据库、Docker 或环境变量影响，必须报告实际失败或跳过原因。

## 范围外

- Elasticsearch、Logstash、Kibana 集成。
- 正文日志搜索、详情和 UI 页面。
- 自动保留期、日志清理或容量管理。
- 将完整参数写入加密 spool；本次按确认结果写入受开关控制的当前普通日志文件。
- 修改无工具请求的流式实时语义。
- 参数 Schema 错误的既有修复机制重设计。
- Git commit 或 pull request。
