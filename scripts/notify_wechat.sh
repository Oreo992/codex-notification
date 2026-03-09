#!/bin/bash
# Codex 微信通知 Hook 脚本
# 读取 Codex 通过 stdin 传入的 JSON payload，发送微信推送通知
#
# 用法（在 .codex/config.toml 中配置）:
#   [[hooks.stop]]
#   command = ["bash", "/path/to/notify_wechat.sh"]
#   async = true
#
#   [[hooks.notification]]
#   command = ["bash", "/path/to/notify_wechat.sh"]
#   async = true
#
# 配置文件 (~/.codex/codex-notification.toml):
#   wechat_token = "your-token"
#   wechat_enabled = true
#
# 获取 Token: https://xtuis.cn/

# ─── JSON 解析工具 ────────────────────────────────────────────────────────────

# 优先用 jq，回退到 python3/python
json_get() {
    local json="$1"
    local key="$2"

    if command -v jq &>/dev/null; then
        echo "$json" | jq -r ".$key // empty" 2>/dev/null
    elif command -v python3 &>/dev/null; then
        python3 -c "import json,sys; d=json.loads(sys.argv[1]); print(d.get('$key',''))" "$json" 2>/dev/null
    elif command -v python &>/dev/null; then
        python -c "import json,sys; d=json.loads(sys.argv[1]); print(d.get('$key',''))" "$json" 2>/dev/null
    else
        # 简单 grep 提取（不处理嵌套 JSON，仅基础场景）
        echo "$json" | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | sed 's/.*":[[:space:]]*"\(.*\)"/\1/' | head -1
    fi
}

# ─── 配置加载 ─────────────────────────────────────────────────────────────────

load_config() {
    local config_file=""

    # 项目级配置（向上查找 .codex 目录）
    local cwd
    cwd="$(pwd)"
    for _ in 1 2 3 4 5 6 7 8; do
        if [ -f "$cwd/.codex/codex-notification.toml" ]; then
            config_file="$cwd/.codex/codex-notification.toml"
            break
        fi
        local parent
        parent="$(dirname "$cwd")"
        [ "$parent" = "$cwd" ] && break
        cwd="$parent"
    done

    # 用户级配置
    if [ -z "$config_file" ] && [ -f "$HOME/.codex/codex-notification.toml" ]; then
        config_file="$HOME/.codex/codex-notification.toml"
    fi

    echo "$config_file"
}

get_config_value() {
    local config_file="$1"
    local key="$2"
    [ -z "$config_file" ] && echo "" && return
    grep -E "^${key}[[:space:]]*=" "$config_file" 2>/dev/null \
        | head -1 \
        | sed -E "s/^${key}[[:space:]]*=[[:space:]]*[\"']?([^\"'#]*)[\"']?.*/\1/" \
        | tr -d '[:space:]'
}

# ─── Payload 解析 ─────────────────────────────────────────────────────────────

parse_payload() {
    local payload="$1"
    local event
    event="$(json_get "$payload" "hook_event_name")"

    local title=""
    local message=""

    case "$event" in
        Notification)
            title="$(json_get "$payload" "title")"
            message="$(json_get "$payload" "message")"
            [ -z "$title" ] && title="Codex"
            ;;
        Stop)
            title="Codex 任务完成"
            message="$(json_get "$payload" "last_assistant_message")"
            # 截取最后 200 个字符
            if [ ${#message} -gt 200 ]; then
                message="${message: -200}"
            fi
            ;;
        TaskCompleted)
            title="$(json_get "$payload" "task_subject")"
            message="$(json_get "$payload" "task_description")"
            local teammate
            teammate="$(json_get "$payload" "teammate_name")"
            [ -z "$title" ] && title="任务完成"
            [ -n "$teammate" ] && message="[$teammate] $message"
            ;;
        SessionStart)
            title="Codex 会话开始"
            message="$(json_get "$payload" "source")"
            ;;
        SessionEnd)
            title="Codex 会话结束"
            message="$(json_get "$payload" "reason")"
            ;;
        *)
            title="Codex 通知"
            message=""
            ;;
    esac

    # 去除首尾空白
    title="${title#"${title%%[! ]*}"}"
    title="${title%"${title##*[! ]}"}"
    message="${message#"${message%%[! ]*}"}"
    message="${message%"${message##*[! ]}"}"

    NOTIFY_TITLE="$title"
    NOTIFY_MESSAGE="$message"
}

# ─── 微信推送 ─────────────────────────────────────────────────────────────────

urlencode() {
    local string="$1"
    if command -v python3 &>/dev/null; then
        python3 -c "import urllib.parse; print(urllib.parse.quote('$string', safe=''))"
    elif command -v python &>/dev/null; then
        python -c "import urllib; print(urllib.quote('$string', safe=''))"
    else
        # 基础编码
        local strlen=${#string}
        local encoded=""
        for (( pos=0; pos<strlen; pos++ )); do
            local c="${string:$pos:1}"
            case "$c" in
                [-_.~a-zA-Z0-9]) encoded+="$c" ;;
                *) printf -v o '%%%02x' "'$c"; encoded+="$o" ;;
            esac
        done
        echo "$encoded"
    fi
}

send_wechat() {
    local token="$1"
    local title="$2"
    local desp="$3"

    local encoded_title
    encoded_title="$(urlencode "$title")"
    local url="https://wx.xtuis.cn/${token}.send?text=${encoded_title}"

    if [ -n "$desp" ]; then
        local encoded_desp
        encoded_desp="$(urlencode "$desp")"
        url="${url}&desp=${encoded_desp}"
    fi

    local http_code
    http_code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "$url")"

    if [ "$http_code" = "200" ]; then
        echo "[codex-notify] 微信推送成功: $title" >&2
        return 0
    else
        echo "[codex-notify] 微信推送失败: HTTP $http_code" >&2
        return 1
    fi
}

# ─── 主逻辑 ───────────────────────────────────────────────────────────────────

main() {
    # 读取 Codex 传入的 stdin JSON
    local payload
    payload="$(cat)"

    # 加载配置
    local config_file
    config_file="$(load_config)"

    local token
    token="$(get_config_value "$config_file" "wechat_token")"
    local enabled
    enabled="$(get_config_value "$config_file" "wechat_enabled")"

    # 默认启用
    [ -z "$enabled" ] && enabled="true"

    if [ -z "$token" ] || [ "$enabled" = "false" ] || [ "$enabled" = "0" ] || [ "$enabled" = "no" ]; then
        echo "{}"
        exit 0
    fi

    # 解析 payload
    parse_payload "$payload"

    # 发送通知
    send_wechat "$token" "$NOTIFY_TITLE" "$NOTIFY_MESSAGE"

    # 返回空 JSON，不阻塞 Codex
    echo "{}"
}

main
