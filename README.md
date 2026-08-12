**# ModelRouter

[![CodeQL](https://github.com/haipengpeng/ModelRouter/actions/workflows/codeql.yml/badge.svg)](https://github.com/haipengpeng/ModelRouter/actions/workflows/codeql.yml)

[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/haipengpeng/ModelRouter/badge)](https://scorecard.dev/viewer/?uri=github.com/haipengpeng/ModelRouter)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

基于Rust的多模型 token 代理项目

针对多模型的Token使用情况，可以通过一个入口统一获得鉴权、模型 路由、配额、用量、Provider 健康、请求证据和运维能力。

> 出于 高并发网络性能、内存占用、长期性能等角度考虑，该项目基于Rust 框架开发，
> 


## 主要能力
- 精确 Token 计数。 
- 有作用域的客户端 API Key、用户、团队、配额、消费控制、Provider 凭证池、冷却和受限回退。
- React 运维控制台和 PostgreSQL 请求、用量、预算与审计账本。
- [x] Docker Compose、systemd、备份恢复、Prometheus 指标和验收脚本。

## 快速开始
```shell
git clone git@github.com:haipengpeng/ModelRouter.git
cd ModelRouter
cp env.example .env
cp config.example.toml config.toml
```


