# netwatch 🖥️

> 网络诊断仪表板 — 集 Ping / Traceroute / DNS 查询 / 端口检测 / HTTP 探测于一体

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![Shell](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)
[![Platform](https://img.shields.io/badge/Platform-macOS%20|%20Linux-orange.svg)](https://github.com)

**netwatch** 是一个轻量级、高可用的网络诊断工具，专为运维工程师和开发者设计。它将常用的网络诊断命令整合为一个统一的仪表板，支持实时监控、批量检测、告警通知和报告生成。

---

## ✨ 特性

- 🚀 **轻量级** — 纯 Bash 脚本，无外部依赖（仅需 `ping`/`dig`/`nc` 等标准工具）
- ⚡ **多种模式** — 支持 Ping / Traceroute / DNS / 端口检测 / HTTP 探测 / 全量诊断
- 🔔 **告警通知** — 支持 Slack / Discord Webhook，异常时自动告警
- 📝 **详细日志** — 所有操作记录到本地日志文件
- 📊 **历史报告** — 生成 JSON 格式的诊断报告
- 🔧 **灵活配置** — 支持命令行参数和配置文件两种方式
- 🌐 **跨平台** — macOS 和 Linux 通用

---

## 🏃 快速开始

### 安装

```bash
# 克隆项目
git clone https://github.com/chensu1234/netwatch.git
cd netwatch

# 添加执行权限
chmod +x bin/netwatch.sh

# 确保依赖已安装 (Linux 通常已自带)
# macOS 用户建议安装 coreutils 和 gnu-sed:
brew install coreutils gnu-sed
```

### 依赖

| 工具 | 说明 | 检查命令 |
|------|------|----------|
| `ping` | ICMP ping | `ping -c 1 127.0.0.1` |
| `dig` | DNS 查询 | `dig -v` |
| `traceroute` | 路由追踪 | `traceroute -v` |
| `nc` / `/dev/tcp` | 端口检测 | `nc -z localhost 80` |
| `curl` | HTTP 探测 | `curl --version` |
| `jq` | JSON 解析（可选） | `jq --version` |

### 基本使用

```bash
# Ping 模式 (默认)
./bin/netwatch.sh -m ping -t google.com

# Traceroute 模式
./bin/netwatch.sh -m traceroute -t github.com

# DNS 查询模式
./bin/netwatch.sh -m dns -t google.com

# 端口检测模式
./bin/netwatch.sh -m port -t example.com -p 443

# HTTP 探测模式
./bin/netwatch.sh -m http -t example.com -p 443

# 全量诊断模式
./bin/netwatch.sh -m all -t example.com

# 使用配置文件批量检测
./bin/netwatch.sh -m ping

# 生成 JSON 报告
./bin/netwatch.sh -r -m ping -t google.com -o report.json
```

### 启用告警通知

```bash
# Slack Webhook
./bin/netwatch.sh -m ping -t google.com -w "https://hooks.slack.com/services/xxx"

# 持续监控 (每 10 秒检测一次)
./bin/netwatch.sh -m ping -t google.com -i 10
```

---

## ⚙️ 配置说明

### 配置文件

编辑 `config/targets.conf`，每行一个目标，格式如下：

```bash
# 基本格式: host[:port][#label]

# 国内站点
baidu.com#百度
aliyun.com#阿里云

# DNS 服务器
8.8.8.8#Google DNS
1.1.1.1#Cloudflare DNS

# 带端口检测
github.com:443#GitHub HTTPS
api.telegram.org:443#Telegram API
```

### 环境变量

| 变量 | 说明 | 默认值 |
|------|------|--------|
| `CONFIG_FILE` | 配置文件路径 | `./config/targets.conf` |
| `LOG_DIR` | 日志目录 | `./log` |
| `LOG_FILE` | 日志文件路径 | `./log/netwatch.log` |
| `REPORT_FILE` | JSON 报告路径 | `./log/report.json` |
| `INTERVAL` | 检测间隔(秒) | `5` |
| `TIMEOUT` | 超时时间(秒) | `5` |
| `WEBHOOK` | 告警 Webhook URL | (空) |

---

## 📋 命令行选项

| 选项 | 说明 | 默认值 |
|------|------|--------|
| `-m, --mode MODE` | 诊断模式：`ping` `traceroute` `dns` `port` `http` `all` | `ping` |
| `-t, --target HOST` | 目标主机 (IP 或域名) | - |
| `-p, --port PORT` | 端口号 (用于 port/http 模式) | `80` |
| `-c, --count N` | ping 包数量 | `4` |
| `-i, --interval SEC` | 检测间隔秒数 | `5` |
| `-T, --timeout SEC` | 超时秒数 | `5` |
| `-w, --webhook URL` | 告警 Webhook URL | - |
| `-C, --config FILE` | 配置文件路径 | `./config/targets.conf` |
| `-o, --output FILE` | JSON 报告输出路径 | `./log/report.json` |
| `-r, --report` | 生成 JSON 报告并退出 | - |
| `-h, --help` | 显示帮助信息 | - |
| `-v, --version` | 显示版本信息 | - |

---

## 📁 项目结构

```
netwatch/
├── bin/
│   └── netwatch.sh          # 主程序脚本
├── config/
│   └── targets.conf        # 目标配置文件
├── log/
│   └── .gitkeep            # 日志目录占位符
├── README.md               # 本文件
└── LICENSE                 # MIT 许可证
```

---

## 🔔 告警通知

### Slack / Discord Webhook

使用 `-w` 选项指定 Webhook URL，异常时会自动发送告警：

```bash
./bin/netwatch.sh -m ping -t google.com -w "https://hooks.slack.com/services/xxx"
```

告警类型与 emoji 对应关系：

| 类型 | Emoji | 触发条件 |
|------|-------|---------|
| `ping` | 📡 | 丢包率 > 0% |
| `port` | 🚪 | 端口关闭 |
| `http` | 🌐 | HTTP 状态码非 2xx |
| `dns` | 🔍 | DNS 查询响应慢 (> 2s) |

---

## 📝 日志说明

日志默认保存在 `./log/netwatch.log`，包含：

- ✅ 启动/停止信息
- 🔍 每一次诊断的详细结果
- ⚠️ 异常状态变化
- 🔔 告警通知记录
- ❌ 错误详情

---

## 🧩 与其他工具对比

| 功能 | netwatch | ping | traceroute | nmap |
|------|----------|------|------------|------|
| Ping | ✅ | ✅ | ❌ | ❌ |
| Traceroute | ✅ | ❌ | ✅ | ❌ |
| DNS 查询 | ✅ | ❌ | ❌ | ❌ |
| 端口检测 | ✅ | ❌ | ❌ | ✅ |
| HTTP 探测 | ✅ | ❌ | ❌ | ❌ |
| Webhook 告警 | ✅ | ❌ | ❌ | ❌ |
| JSON 报告 | ✅ | ❌ | ❌ | ❌ |
| 零依赖 | ✅ | ✅ | ❌ | ❌ |

---

## 🛠️ 进阶用法

### 定时任务 (Cron)

```bash
# 每 5 分钟检测一次配置中的所有目标
*/5 * * * * cd /path/to/netwatch && ./bin/netwatch.sh -m ping >> log/cron.log 2>&1
```

### 管道使用

```bash
# 查看最近 20 条日志
tail -n 20 log/netwatch.log

# 过滤告警
grep "ALERT" log/netwatch.log

# 统计丢包率
grep "packet loss" log/netwatch.log
```

### 多实例监控

```bash
# 终端 1: 监控 Google
./bin/netwatch.sh -m ping -t google.com -i 5

# 终端 2: 监控 GitHub
./bin/netwatch.sh -m http -t github.com -p 443 -i 10
```

---

## 📄 许可证

本项目基于 [MIT 许可证](LICENSE) 开源。

---

## 📝 CHANGELOG

### v1.0.0 (2026-03-30)

- ✨ 初始版本发布
- ✅ 支持 Ping / Traceroute / DNS / 端口检测 / HTTP 探测
- 🔔 Slack/Discord Webhook 告警
- 📝 日志记录与 JSON 报告生成
- 🌐 支持 macOS 和 Linux
