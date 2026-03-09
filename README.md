# Codex 通知插件

为 [Codex CLI](https://github.com/openai/codex) 提供微信和 Bark 推送通知，在任务完成时自动发送提醒。

## 支持的通知方式

| 方式 | 说明 |
|------|------|
| **微信推送** | 通过 [xtuis.cn](https://xtuis.cn/) 推送到微信（Server酱） |
| **Bark 推送** | 推送到 iOS Bark 应用，通知持久保留 |

## 支持的 Hook 事件

| 事件 | 触发场景 |
|------|----------|
| `Stop` | Codex 完成任务时 |
| `Notification` | Codex 发出内部通知时（如需要权限确认） |
| `TaskCompleted` | 多 Agent 场景下子任务完成时 |

---

## 快速安装

### macOS / Linux

```bash
# 1. 复制通知脚本
mkdir -p ~/.codex/scripts
cp /path/to/codex/scripts/notify.sh ~/.codex/scripts/
chmod +x ~/.codex/scripts/notify.sh

# 2. 创建通知配置文件
cp /path/to/codex/codex-notification.toml.example ~/.codex/codex-notification.toml
# 编辑填入 wechat_token 或 bark_url
nano ~/.codex/codex-notification.toml

# 3. 追加 Hook 配置到 Codex 全局配置
cat >> ~/.codex/config.toml << 'EOF'

[[hooks.stop]]
name = "notify-on-stop"
command = ["bash", "/Users/yourname/.codex/scripts/notify.sh"]
async = true

[[hooks.notification]]
name = "notify-on-notification"
command = ["bash", "/Users/yourname/.codex/scripts/notify.sh"]
async = true

[[hooks.task_completed]]
name = "notify-on-task-completed"
command = ["bash", "/Users/yourname/.codex/scripts/notify.sh"]
async = true
EOF

# 4. 测试
echo '{"hook_event_name": "Stop", "last_assistant_message": "安装测试成功", "session_id": "test"}' \
  | bash ~/.codex/scripts/notify.sh
```

> 注意：将 `/Users/yourname/` 替换为你的实际用户目录路径。

### Windows（PowerShell）

```powershell
# 1. 复制通知脚本
New-Item -ItemType Directory -Force -Path "$HOME\.codex\scripts" | Out-Null
Copy-Item /path/to/codex/scripts/notify.ps1 "$HOME\.codex\scripts\"

# 2. 创建通知配置文件
Copy-Item /path/to/codex/codex-notification.toml.example "$HOME\.codex\codex-notification.toml"
# 编辑填入 wechat_token 或 bark_url
notepad "$HOME\.codex\codex-notification.toml"

# 3. 将 Hook 配置追加到 Codex 全局配置
# 编辑 %USERPROFILE%\.codex\config.toml，添加以下内容（路径替换为实际路径）：
notepad "$HOME\.codex\config.toml"
```

在 `config.toml` 中添加：
```toml
[[hooks.stop]]
name = "notify-on-stop"
command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:\\Users\\yourname\\.codex\\scripts\\notify.ps1"]
async = true

[[hooks.notification]]
name = "notify-on-notification"
command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:\\Users\\yourname\\.codex\\scripts\\notify.ps1"]
async = true

[[hooks.task_completed]]
name = "notify-on-task-completed"
command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:\\Users\\yourname\\.codex\\scripts\\notify.ps1"]
async = true
```

```powershell
# 4. 测试
'{"hook_event_name": "Stop", "last_assistant_message": "安装测试成功", "session_id": "test"}' `
  | powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.codex\scripts\notify.ps1"
```

---

## 使用 AI 辅助配置（推荐）

将 `SKILL.md` 提供给 Codex AI，让 AI 引导你完成配置：

```bash
# 在 Codex 对话中，将 SKILL.md 加入上下文
codex --instructions /path/to/codex/SKILL.md
# 然后告诉 AI：
# "帮我配置 Codex 通知"
# "设置微信推送通知"
# "帮我配置 Bark 通知"
```

AI 会自动：
1. 检测你的操作系统
2. 检查脚本是否已安装
3. 引导你填写通知账号信息
4. 更新配置文件
5. 测试通知是否成功

---

## 通知配置文件

**位置**：`~/.codex/codex-notification.toml`（用户级，对所有项目生效）
**项目级**：`.codex/codex-notification.toml`（优先于用户级）

| 配置项 | 类型 | 默认 | 说明 |
|--------|------|------|------|
| `local_enabled` | bool | true | 是否启用 Windows 本地桌面通知（仅 notify.ps1） |
| `local_timeout_ms` | int | 5000 | 桌面通知显示时长（毫秒，最小 1000） |
| `wechat_token` | string | 空 | xtuis.cn 微信 Token |
| `wechat_enabled` | bool | true | 是否启用微信推送 |
| `bark_url` | string | 空 | Bark 推送 URL |
| `bark_enabled` | bool | true | 是否启用 Bark 推送 |
| `bark_group` | string | Codex | Bark 消息分组 |
| `bark_sound` | string | 空 | Bark 铃声（bell, alarm 等） |

---

## 获取推送账号

### 微信推送（xtuis.cn）

1. 访问 [https://xtuis.cn/](https://xtuis.cn/)
2. 微信扫码关注公众号
3. 获取专属 Token，填入 `wechat_token`

### Bark（iOS）

1. App Store 下载 [Bark](https://apps.apple.com/app/bark-customed-notifications/id1403753865)
2. 打开 App 复制推送 URL（格式：`https://api.day.app/your-key`）
3. 填入 `bark_url`

---

## 让 AI 在 Codex 中主动发送通知

将以下内容添加到你的项目 `.codex/instructions.md` 或 `CODEX.md`，让 AI 在完成重要任务后主动通知你：

### macOS / Linux

```markdown
## 通知功能配置

在以下场景主动发送通知：
1. 长时间任务（构建、测试、部署）完成时
2. 需要用户确认重要操作时
3. 代码审查、PR 创建等重要里程碑完成时
4. 出现错误或构建失败时

发送通知命令：
\```bash
echo '{"hook_event_name": "Notification", "title": "<标题>", "message": "<内容>"}' \
  | bash ~/.codex/scripts/notify.sh
\```
```

### Windows

```markdown
## 通知功能配置

在以下场景主动发送通知：
1. 长时间任务（构建、测试、部署）完成时
2. 需要用户确认重要操作时
3. 代码审查、PR 创建等重要里程碑完成时
4. 出现错误或构建失败时

发送通知命令：
\```powershell
'{"hook_event_name": "Notification", "title": "<标题>", "message": "<内容>"}' `
  | powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.codex\scripts\notify.ps1"
\```
```

---

## 文件结构

```
codex/
├── SKILL.md                           # Codex AI 技能定义（供 AI 读取，引导配置流程）
├── scripts/
│   ├── notify.sh                      # macOS/Linux 合并版（推荐）
│   ├── notify_wechat.sh               # macOS/Linux 仅微信
│   ├── notify_bark.sh                 # macOS/Linux 仅 Bark
│   └── notify.ps1                     # Windows PowerShell 合并版
├── codex-notification.toml.example    # 通知配置文件示例
├── config.toml.example                # Codex hooks 配置示例
└── README.md                          # 本文件
```

### SKILL.md 的作用

`SKILL.md` 是给 **Codex AI** 读取的技能定义文件，包含：
- 配置流程的完整步骤（如何检查、引导用户、写入配置）
- 各平台的测试命令
- 主动发送通知的命令格式
- 故障排查指南

当你在 Codex 会话中提到"配置通知"、"设置 Bark"、"帮我开启微信提醒"等，AI 会按照 SKILL.md 中的流程引导你完成配置。

---

## 脚本说明

| 脚本 | 平台 | 说明 |
|------|------|------|
| `notify.sh` | macOS / Linux | 合并版，同时支持微信和 Bark（推荐） |
| `notify_wechat.sh` | macOS / Linux | 仅微信推送 |
| `notify_bark.sh` | macOS / Linux | 仅 Bark 推送 |
| `notify.ps1` | Windows | 合并版，同时支持微信和 Bark |

**bash 脚本依赖：**
- `curl`：必须（发送 HTTP 请求）
- `jq`：可选，JSON 解析更精确；无则自动回退到 python3

**PowerShell 脚本依赖：**
- PowerShell 5.1+（Windows 自带，无需额外安装）

---

## 通知内容说明

| 事件 | 通知标题 | 通知内容 |
|------|----------|----------|
| `Stop` | `Codex 任务完成` | 最后一条 AI 消息摘要（最多 200 字符） |
| `Notification` | Codex 内部通知标题 | 通知消息内容 |
| `TaskCompleted` | 任务主题 | 任务描述 |

---

## 常见问题

**Q: 没有收到通知？**
1. 检查配置文件：`cat ~/.codex/codex-notification.toml`
2. 手动运行测试命令（见快速安装第4步）
3. 确认 `wechat_token` 或 `bark_url` 已正确填写
4. 确认 `curl` 已安装：`which curl`

**Q: Hook 没有触发？**
- 修改 `~/.codex/config.toml` 后需要重启 Codex 才能生效
- 确认 `config.toml` 中的 `[hooks]` 表已存在且格式正确

**Q: macOS/Linux JSON 解析报错？**
- 安装 `jq`：`brew install jq` 或 `apt install jq`

**Q: Windows 脚本执行策略报错？**
- 使用完整的 `-ExecutionPolicy Bypass` 参数：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "...\notify.ps1"
  ```
