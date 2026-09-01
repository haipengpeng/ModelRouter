# ModelRouter - Rust 项目架构文档

## 项目概述
Anthropic 和 OpenAI 两大协议


**ModelRouter** 是一个自托管的多协议模型网关，支持 Anthropic Claude 和 OpenAI 兼容的 LLM 工作流。它提供统一的 API 接口、企业级认证、成本控制、使用跟踪和智能路由等功能。

- **项目名**: model-Router
- **版本**: 0.1.0
- **Rust 版本**: 1.96+
- **License**: MIT
- **仓库**: https://github.com/haipengpeng/ModelRouter

---

## 技术栈

### 核心依赖

| 依赖 | 版本 | 用途 |
|-----|-----|------|
| **tokio** | 1.0 | 异步运行时，多线程支持 |
| **axum** | 0.8 | Web 框架，基于 tower 的现代 HTTP 服务器 |
| **sqlx** | 0.8 | 类型安全的 SQL 查询工具，支持 PostgreSQL |
| **reqwest** | 0.12 | 异步 HTTP 客户端，用于下游 API 调用 |
| **serde** | 1.0 | 序列化/反序列化框架 |
| **openidconnect** | 4.0.1 | OIDC 认证支持 |
| **tower-http** | 0.6 | 中间件：请求追踪、请求ID、限流 |
| **tracing** | 0.1 | 结构化日志和分布式追踪 |
| **argon2** | 0.5 | 密码哈希算法 |
| **uuid** | 1.0 | UUID 生成和序列化 |

### 编译优化

- **LTO**: thin
- **代码生成单元**: 1（完整优化）
- **符号剥离**: enabled（减少二进制大小）

---

## 项目结构

```
src/
├── main.rs                    # 应用入口
├── lib.rs                     # 库入口，模块声明
├── server.rs                  # 服务器启动和初始化
├── cli.rs                     # CLI 命令处理
│
├── # 核心认证与授权
├── auth.rs                    # 认证存储、登录逻辑（本地+OIDC）
├── oidc.rs                    # OpenID Connect 服务集成
│
├── # 配置管理
├── config.rs                  # 应用配置、验证和解析
├── deployment.rs              # 部署环境验证
│
├── # 数据持久化
├── database.rs                # PostgreSQL 连接池配置
├── storage.rs                 # 存储抽象层
├── control.rs                 # 控制面存储（用户、团队、配额）
├── enterprise_ledger.rs       # 企业账本（使用量、预算、审计）
│
├── # 域模型
├── types.rs                   # 核心数据结构（请求/响应）
├── domain.rs                  # 业务域逻辑
├── error.rs                   # 错误处理
│
├── # 路由与 API
├── routes.rs                  # 路由聚合、AppState、中间件
├── routes/
│   ├── client_api.rs          # 客户端 API（推理请求）
│   ├── admin_api_keys.rs      # API 密钥管理
│   ├── admin_providers.rs     # 提供商管理
│   ├── admin_users.rs         # 用户和团队管理
│   ├── governance.rs          # 治理规则管理
│   ├── dashboard_view.rs      # 仪表板视图
│   ├── logs_view.rs           # 日志视图
│   ├── provider_view.rs       # 提供商视图
│   ├── settings_view.rs       # 设置视图
│   └── ops.rs                 # 运维 API（健康检查等）
│
├── # 提供商集成
├── providers/
│   ├── mod.rs                 # 提供商抽象接口
│   ├── anthropic.rs           # Anthropic Claude API
│   ├── openai_compat.rs       # OpenAI 兼容协议
│   ├── openai_stream.rs       # OpenAI 流式响应处理
│   ├── openai_client_stream.rs# 客户端流式请求处理
│   ├── deepseek_account.rs    # Deepseek 账户管理
│   └── token_counting.rs      # Token 计数器
├── provider_credentials.rs    # 提供商凭证管理
├── provider_status.rs         # 提供商状态监控
│
├── # 智能路由与控制流
├── smart_router.rs            # 智能路由引擎
├── control.rs                 # 控制面存储（配置、配额）
├── control_view.rs            # 控制面视图（渲染逻辑）
│
├── # 企业功能
├── enterprise_ledger.rs       # 企业使用量跟踪、预算管理
├── governance.rs              # 治理规则和本地调度器
├── policy.rs                  # 策略引擎
├── pricing.rs                 # 价格计算
├── exchange.rs                # 汇率/成本交换
├── fidelity.rs                # Anthropic 到 OpenAI 协议转换保真度
│
├── # 流和生命周期管理
├── stream_lifecycle.rs        # 流状态机、生命周期事件
├── finalization.rs            # 优雅关闭和清理
│
├── # 工具和辅助功能
├── tool_use.rs                # 工具使用验证和处理
├── http.rs                    # HTTP 传输层、请求头处理
├── metrics.rs                 # 指标收集和聚合
├── usage.rs                   # 使用量计算
├── version.rs                 # 版本信息
└── error.rs                   # 全局错误类型

tests/
├── config_validate.rs         # 配置验证集成测试
└── migration_preserves_history.rs # 数据库迁移测试
```

---

## 核心架构设计

### 1. 分层架构

```
┌─────────────────────────────────────────────────┐
│  HTTP Layer (Axum Router)                       │
│  - 路由定义、中间件、请求处理                    │
└────────────────┬────────────────────────────────┘
                 │
┌────────────────▼────────────────────────────────┐
│  API Handler Layer (routes/*)                   │
│  - 请求验证、业务逻辑、响应格式化               │
└────────────────┬────────────────────────────────┘
                 │
┌────────────────▼────────────────────────────────┐
│  Domain Logic Layer                             │
│  - SmartRouter (智能路由)                        │
│  - Governance (治理)                            │
│  - Policy (策略)                                │
│  - Pricing (价格计算)                           │
└────────────────┬────────────────────────────────┘
                 │
┌────────────────▼────────────────────────────────┐
│  Provider Integration Layer (providers/*)       │
│  - Anthropic、OpenAI、Deepseek 集成              │
│  - 协议转换、流处理                              │
└────────────────┬────────────────────────────────┘
                 │
┌────────────────▼────────────────────────────────┐
│  Data Layer                                     │
│  - Control Store (配置/控制)                    │
│  - Enterprise Ledger (使用量/预算)              │
│  - Auth Store (认证)                            │
└────────────────┬────────────────────────────────┘
                 │
┌────────────────▼────────────────────────────────┐
│  Storage Layer (Database)                       │
│  - PostgreSQL Pool                              │
│  - SQLx (类型安全查询)                          │
└─────────────────────────────────────────────────┘
```

### 2. 应用状态 (AppState)

```rust
pub struct AppState {
    pub config: Arc<RuntimeConfig>,
    pub auth: Arc<AuthStore>,
    pub oidc: Arc<OidcService>,
    pub control: Arc<ControlStore>,
    pub security: Arc<GatewaySecurityPolicy>,
    pub rate_limiter: Arc<RateLimiter>,
    pub stream_permits: Arc<Semaphore>,
    pub trusted_proxies: Arc<TrustedProxyConfig>,
    pub transport: HttpTransport,
    pub metrics: Arc<Metrics>,
    pub smart_router: Arc<SmartRouter>,
    pub governance: Arc<GovernanceStore>,
    pub local_scheduler: LocalScheduler,
    pub ledger: Arc<EnterpriseLedger>,
    pub finalizers: Arc<FinalizationTracker>,
}
```

所有组件都包装在 `Arc` 中以支持跨线程的安全共享。

---

## 请求流程

### 客户端推理请求流程

```
1. 客户端请求
   ↓
2. HTTP 中间件
   - 请求ID 生成/传播
   - 可信代理识别
   - 速率限制检查
   ↓
3. 认证 (AuthStore)
   - API 密钥验证
   - 用户/团队识别
   ↓
4. 智能路由 (SmartRouter)
   - 模型映射（别名 → 实际模型）
   - 提供商选择（成本、可用性、配配置）
   ↓
5. 策略验证 (Policy)
   - 速率限制
   - 配额检查
   - 数据分类验证
   ↓
6. 提供商特定转换
   - 协议转换 (Anthropic → OpenAI)
   - 工具使用验证
   - Token 计数
   ↓
7. 下游 API 调用 (HttpTransport)
   - 请求发送
   - 流式响应处理
   ↓
8. 使用量记录 (EnterpriseLedger)
   - Input tokens
   - Output tokens
   - 成本计算
   ↓
9. 响应返回
```

### 认证流程

```
┌─────────────────────────┐
│   客户端凭证            │
└────────────┬────────────┘
             │
             ▼
   ┌─────────────────────┐
   │  本地认证 (AuthStore) │
   │  - API 密钥验证     │
   │  - 密码验证         │
   └────────┬────────────┘
            │
     ┌──────┴──────┐
     │             │
   成功        失败 ▼
     │      ┌──────────────┐
     │      │ OIDC 流程    │
     │      │ (OidcService)│
     │      └──────┬───────┘
     │             │
     ▼             ▼
  ┌─────────────────────┐
  │  发行会话/令牌      │
  └─────────────────────┘
```

---

## 核心模块详解

### A. 认证模块 (auth.rs, oidc.rs)

**职责**:
- 本地认证（用户名/密码、API 密钥）
- OpenID Connect 集成
- 会话管理
- 密码哈希 (Argon2)

**关键类型**:
- `AuthStore`: 认证状态存储
- `PublicUser`: 用户公开信息
- `LoginInput`: 本地登录请求
- `FederatedLoginInput`: OIDC 登录请求

---

### B. 配置系统 (config.rs)

**职责**:
- 从 TOML 和环境变量加载配置
- 配置验证（错误和警告）
- 运行时配置管理

**关键类型**:
- `AppConfig`: 应用配置
- `RuntimeConfig`: 运行时配置包装器
- `ProviderConfig`: 提供商配置
- `ConfigIssueSeverity`: 验证问题级别

---

### C. 智能路由引擎 (smart_router.rs)

**职责**:
- 模型别名映射
- 提供商选择逻辑（基于成本、可用性、配置）
- 路由决策缓存

**关键决策因素**:
- 提供商可用性
- 成本考虑
- 配额限制
- 用户配置偏好

---

### D. 企业账本 (enterprise_ledger.rs)

**职责**:
- 追踪每个请求的令牌使用量
- 团队和用户级别的预算管理
- 成本计算和聚合
- 过期租赁协调

**关键流程**:
- 写入使用量记录
- 查询和聚合使用量
- 审计事件记录
- 预算限制实施

---

### E. 提供商集成 (providers/*)

**支持的提供商**:

1. **Anthropic** (anthropic.rs)
   - Claude 模型支持
   - 原生协议处理

2. **OpenAI 兼容** (openai_compat.rs)
   - 标准 OpenAI API
   - Deepseek、GLM 等兼容实现

3. **特殊处理**:
   - 流式响应 (openai_stream.rs, openai_client_stream.rs)
   - Token 计数 (token_counting.rs)
   - Deepseek 账户管理 (deepseek_account.rs)

**协议转换** (fidelity.rs):
- Anthropic → OpenAI 请求/响应转换
- 工具使用兼容性验证

---

### F. 治理与策略 (governance.rs, policy.rs)

**治理存储**:
- 数据分类规则
- 路由配置
- 执行模式定义

**策略引擎**:
- 速率限制实施
- 配额检查
- 数据分类验证
- 流量类别应用

**本地调度器**:
- 定期任务执行
- 配置热重载

---

### G. 路由和 API (routes/)

**路由分类**:

1. **客户端 API** (client_api.rs)
   - POST `/v1/messages` - 推理请求
   - POST `/v1/messages/batch` - 批量请求
   - 流式响应支持

2. **管理 API** (admin_*)
   - 用户和团队管理
   - API 密钥管理
   - 提供商和凭证管理
   - 配额配置

3. **视图 API** (dashboard_view.rs, logs_view.rs 等)
   - 仪表板数据
   - 日志查询
   - 提供商状态
   - 设置管理

4. **运维 API** (ops.rs)
   - 健康检查
   - 指标导出
   - 诊断端点

---

## 异步和并发模型

### Tokio 运行时
- 多线程运行时 (`rt-multi-thread`)
- 支持 CPU 密集型任务 (`process` feature)
- 信号处理 (`signal` feature)

### 流并发控制
```rust
stream_permits: Arc<Semaphore>
// 限制并发流的数量
// 使用 permit() 获取许可，防止资源耗尽
```

### 优雅关闭
```rust
FinalizationTracker
// 追踪活跃的最终化操作
// 等待所有操作完成（带超时）
// 优雅关闭期间的缓冲
```

---

## 数据持久化

### 数据库架构

**两个数据库**:
1. **Control DB** (MODELROUTER_DATABASE_URL)
   - 用户、团队、API 密钥
   - 提供商配置
   - 配额设置
   - 审计日志

2. **Enterprise DB** (MODELROUTER_ENTERPRISE_DATABASE_URL，可选)
   - 使用量记录
   - 预算跟踪
   - 租赁管理

**连接池**:
- SQLx 管理的 PostgreSQL 连接池
- 默认大小: 16 连接
- 可配置的获取超时和 TLS 模式

---

## 中间件和跨切关注点

### 中间件栈 (tower-http)

```
1. SetRequestIdLayer    # 生成请求 ID
2. PropagateRequestIdLayer # 传播到下游
3. TraceLayer           # 结构化日志
4. ConcurrencyLimitLayer # 并发限制
```

### 自定义中间件

- **身份识别**: 从请求头提取客户身份
- **可信代理**: 识别代理 IP
- **流量分类**: 应用流量类别标记
- **数据分类**: 应用数据分类规则

---

## 指标和可观测性

### 指标收集 (metrics.rs)

**追踪的指标**:
- 路由决策
- 提供商调用
- 使用量聚合
- 错误率
- 延迟分布

**报告方式**:
- 结构化日志 (tracing)
- 运维 API 端点

### 日志级别

- **默认**: `model_router=info,tower_http=info,axum=info`
- **可配置**: 通过 `RUST_LOG` 环境变量

---

## 错误处理

### 错误类型 (error.rs)

统一的 `AppError` 枚举，包含:
- 配置错误
- 数据库错误
- 认证错误
- 提供商错误
- 客户端错误 (4xx)
- 服务器错误 (5xx)

### 错误传播

使用 `thiserror` 和 `?` 操作符
自动转换为 HTTP 响应状态码

---

## 部署和启动流程

### 启动顺序 (server.rs)

```
1. 配置加载和验证
   ↓
2. 部署环境检查
   ↓
3. 数据库连接池创建
   ↓
4. 企业账本初始化
   - 连接数据库
   - 协调过期租赁
   - 启动后台协调器
   ↓
5. 服务组件初始化
   - AuthStore (从 DB 或启用新引导)
   - OidcService
   - ControlStore
   - Metrics
   - SmartRouter
   - Governance
   ↓
6. HTTP 服务器绑定和启动
   ↓
7. 优雅关闭处理
   - 信号捕获
   - 活跃请求排空
   - 最终化操作等待
```

---

## 环境变量配置

### 必需配置

```
MODELROUTER_DATABASE_URL        # 控制数据库 (PostgreSQL)
MODELROUTER_BIND_ADDR           # 监听地址 (默认: 127.0.0.1:3000)
```

### 可选企业配置

```
MODELROUTER_ENTERPRISE_MODE             # 启用企业功能
MODELROUTER_ENTERPRISE_DATABASE_URL     # 企业数据库
MODELROUTER_DATABASE_TLS_MODE           # TLS 模式
MODELROUTER_DATABASE_MAX_CONNECTIONS    # 池大小
MODELROUTER_DATABASE_ACQUIRE_TIMEOUT_SECS  # 获取超时
```

### 安全配置

```
MODELROUTER_JWT_SECRET         # JWT 签名密钥
MODELROUTER_OIDC_CLIENT_ID     # OIDC 客户端 ID
MODELROUTER_OIDC_CLIENT_SECRET # OIDC 客户端密钥
```

---

## 测试策略

### 测试文件

1. **config_validate.rs** - 配置验证集成测试
2. **migration_preserves_history.rs** - 数据库迁移测试

### 测试覆盖

- 配置加载和验证
- 数据库迁移和数据完整性
- (可扩展) 认证、路由、提供商集成

### 运行测试

```bash
cargo test
```

---

## 性能优化

### 编译优化

```toml
[profile.release]
codegen-units = 1          # 完整优化传递
lto = "thin"               # 链时优化
strip = "symbols"          # 减少二进制大小
```

### 运行时优化

- 异步 I/O（Tokio）
- 连接池管理
- 缓存（路由决策、配置）
- 批量处理支持
- 流式响应处理

---

## 扩展指南

### 添加新提供商

1. 在 `providers/` 中创建 `{provider_name}.rs`
2. 实现提供商特定的请求/响应处理
3. 在 `providers/mod.rs` 中注册
4. 添加配置支持到 `config.rs`

### 添加新 API 端点

1. 在 `routes/{feature_name}.rs` 中创建处理函数
2. 在 `routes.rs` 中注册路由
3. 实现必要的认证/授权检查
4. 添加到集成测试

### 添加新指标

1. 在 `metrics.rs` 中定义指标
2. 在相关模块中调用 `metrics.record_*`
3. 在 `/metrics` 端点导出

---

## 安全考虑

### 认证

- API 密钥存储：Argon2 哈希
- OIDC 集成：OpenID Connect 标准流程
- 会话管理：支持 JWT 和本地存储

### 数据隐私

- 数据分类规则
- 审计日志跟踪
- 请求/响应签名验证

### 速率限制和配额

- 全局速率限制
- 用户/团队配额
- 提供商特定限制

---

## 开发工作流

### 设置开发环境

```bash
# 克隆仓库
git clone https://github.com/haipengpeng/ModelRouter.git
cd ModelRouter

# 复制配置模板
cp config.example.toml config.toml

# 配置本地 PostgreSQL（或 Docker）
# 更新 config.toml 中的数据库连接

# 运行迁移（如适用）
cargo sqlx migrate run

# 启动开发服务器
cargo run
```

### 代码风格

- 遵循 Rust 官方风格指南
- 使用 `cargo fmt` 格式化
- 使用 `cargo clippy` 检查
- 文档注释必需的公开 API

### 依赖安全

- 使用 `cargo audit` 检查已知漏洞
- 定期更新依赖
- 最小化外部依赖

---

## 总结

ModelRouter 是一个精心构建的 Rust 网关应用，展现了现代异步系统设计的最佳实践：

- **清晰的分层架构**: 从 HTTP 层到数据层的明确分离
- **类型安全**: 利用 Rust 的类型系统进行编译时验证
- **异步优先**: 基于 Tokio 的高并发处理
- **可维护性**: 模块化设计，易于扩展
- **企业就绪**: 支持认证、审计、预算、治理等企业功能

这个架构为构建可靠、高性能的多租户 API 网关提供了坚实的基础。
