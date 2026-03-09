---
name: codex-notify
description: |
  This skill should be used when the user asks to "configure Codex notifications", "set up Bark for Codex",
  "configure WeChat push for Codex", "enable Codex push alerts", "notify me when Codex finishes",
  or mentions setting up hooks for Codex task completion.
  Also use when AI needs to proactively send notifications after completing important tasks in a Codex session.
---

# Codex Notification Configuration and Usage

This skill helps configure and send push notifications (WeChat / Bark / local desktop) for Codex CLI.

## Configuration Files

### Notification Config

**User-level** (applies to all projects): `~/.codex/codex-notification.toml`
**Project-level** (overrides user-level): `.codex/codex-notification.toml`

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `local_enabled` | boolean | true | Enable Windows local desktop notification (notify.ps1 only) |
| `local_timeout_ms` | int | 5000 | Desktop notification display duration in ms (min 1000) |
| `wechat_token` | string | empty | WeChat Token from https://xtuis.cn/ |
| `wechat_enabled` | boolean | true | Enable WeChat push |
| `bark_url` | string | empty | Bark push URL, e.g. `https://api.day.app/your-key` |
| `bark_enabled` | boolean | true | Enable Bark push |
| `bark_group` | string | Codex | Bark message group |
| `bark_sound` | string | empty | Bark ringtone (bell, alarm, etc.) |

Config file format:
```toml
local_enabled = true
local_timeout_ms = 5000
wechat_token = "your-token"
wechat_enabled = true
bark_url = "https://api.day.app/your-key"
bark_enabled = true
bark_group = "Codex"
bark_sound = ""
```

### Codex Hooks Config

**Location**: `~/.codex/config.toml` (user-level) or `.codex/config.toml` (project-level)

#### macOS / Linux
```toml
[hooks]

[[hooks.stop]]
name = "notify-on-stop"
command = ["bash", "/path/to/notify.sh"]
async = true

[[hooks.notification]]
name = "notify-on-notification"
command = ["bash", "/path/to/notify.sh"]
async = true

[[hooks.task_completed]]
name = "notify-on-task-completed"
command = ["bash", "/path/to/notify.sh"]
async = true
```

#### Windows
```toml
[hooks]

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

## Script Locations

After installation, scripts should be at:
- **macOS/Linux**: `~/.codex/scripts/notify.sh`
- **Windows**: `%USERPROFILE%\.codex\scripts\notify.ps1`

## Operation Steps

### Setup Notifications (Full Setup Flow)

**IMPORTANT: Always check existing configuration first before making changes.**

1. **Detect platform**
   - Check if running on Windows: look for `USERPROFILE` env var or use Bash to check `uname`
   - macOS/Linux → use `notify.sh` commands
   - Windows → use `notify.ps1` commands

2. **Check if scripts are installed**
   - macOS/Linux: Check if `~/.codex/scripts/notify.sh` exists
   - Windows: Check if `%USERPROFILE%\.codex\scripts\notify.ps1` exists
   - If NOT installed: Tell user to copy the script first, then guide them with commands

3. **Check existing notification config**
   - Read `~/.codex/codex-notification.toml` (or `%USERPROFILE%\.codex\codex-notification.toml`)
   - If already configured, show current settings and ask if user wants to modify

4. **Collect user's notification credentials**
   - Ask which notification method they want: WeChat / Bark / Both
   - For WeChat: Ask for Token (guide to https://xtuis.cn/ if they don't have one)
   - For Bark: Ask for URL (guide to download Bark app if needed)

5. **Write notification config file**
   - Create or update `~/.codex/codex-notification.toml`
   - Only include fields the user has provided

6. **Check existing Codex hooks config**
   - Read `~/.codex/config.toml`
   - Check if hook entries for `stop` / `notification` / `task_completed` already exist
   - If already configured, skip or ask if user wants to update

7. **Write Codex hooks config**
   - Add hook entries to `~/.codex/config.toml`
   - Use the correct script path based on platform
   - Preserve any existing hooks content

8. **Test the setup**
   - Run a test notification using the appropriate command below
   - Confirm with user that notification was received

9. **Ask about CODEX.md / project instructions**
   - Ask if user wants to add proactive notification instructions to their project's `.codex/instructions.md` or `CODEX.md`
   - If yes, write the appropriate proactive notification template (see "Proactive Notifications" section below)

### Configure WeChat Only

1. Check `~/.codex/codex-notification.toml` for existing `wechat_token`
2. If not set, guide user to get token from https://xtuis.cn/
3. Add/update `wechat_token` in config file
4. Add `[[hooks.stop]]` and `[[hooks.notification]]` to `~/.codex/config.toml`
5. Test with command below

### Configure Bark Only

1. Check `~/.codex/codex-notification.toml` for existing `bark_url`
2. If not set, tell user to download Bark from App Store and copy their push URL
3. Add/update `bark_url` in config file
4. Add hook entries to `~/.codex/config.toml`
5. Test with command below

## Testing Commands

### macOS / Linux — Test WeChat
```bash
echo '{"hook_event_name": "Stop", "last_assistant_message": "测试通知：Codex 任务完成", "session_id": "test"}' \
  | bash ~/.codex/scripts/notify.sh
```

### macOS / Linux — Test Bark
```bash
echo '{"hook_event_name": "Notification", "title": "Codex 测试", "message": "Bark 推送测试成功", "notification_type": "info"}' \
  | bash ~/.codex/scripts/notify.sh
```

### Windows — Test WeChat
```powershell
'{"hook_event_name": "Stop", "last_assistant_message": "测试通知：Codex 任务完成", "session_id": "test"}' `
  | powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.codex\scripts\notify.ps1"
```

### Windows — Test Bark
```powershell
'{"hook_event_name": "Notification", "title": "Codex 测试", "message": "Bark 推送测试成功", "notification_type": "info"}' `
  | powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.codex\scripts\notify.ps1"
```

## Proactive Notifications

When the user asks AI to send a notification proactively, or after completing important tasks:

### macOS / Linux

Read config from `~/.codex/codex-notification.toml`, then call the script directly:

```bash
# 任务完成通知
echo '{"hook_event_name": "Stop", "last_assistant_message": "<task summary here>", "session_id": "manual"}' \
  | bash ~/.codex/scripts/notify.sh

# 或者直接构建更精确的 payload
echo "{\"hook_event_name\": \"Notification\", \"title\": \"<title>\", \"message\": \"<message>\"}" \
  | bash ~/.codex/scripts/notify.sh
```

### Windows

```powershell
"{`"hook_event_name`": `"Notification`", `"title`": `"<title>`", `"message`": `"<message>`"}" `
  | powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.codex\scripts\notify.ps1"
```

### Proactive Notification Scenarios

Send proactively in these scenarios:
1. **Long task completion** — builds, tests, deployments finished
2. **User confirmation needed** — important decisions, risky operations
3. **Important milestones** — code review done, PR created
4. **Error alerts** — build failed, tests not passing

### CODEX.md Proactive Notification Template

If user wants AI to proactively notify, suggest adding this to their project's instructions file:

```markdown
## 通知功能配置

### 通知发送方法
Codex 任务完成后，通过 Bash 工具发送通知：

# macOS/Linux
echo '{"hook_event_name": "Notification", "title": "<标题>", "message": "<内容>"}' \
  | bash ~/.codex/scripts/notify.sh

# Windows
'{"hook_event_name": "Notification", "title": "<标题>", "message": "<内容>"}' `
  | powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.codex\scripts\notify.ps1"

### 主动通知场景
在以下场景主动发送通知：
1. 长时间任务（构建、测试、部署）完成时
2. 需要用户确认重要操作时
3. 重要里程碑（代码审查、PR 创建）完成时
4. 出现错误或构建失败时
```

## Troubleshooting

- **No notification received**: Check `~/.codex/codex-notification.toml` exists and token/URL is set correctly
- **Script not found**: Ensure `~/.codex/scripts/notify.sh` (or `.ps1`) exists and is executable (`chmod +x`)
- **JSON parse error**: Ensure `jq` or `python3` is installed (macOS/Linux)
- **Hook not triggering**: Restart Codex after modifying `~/.codex/config.toml`
