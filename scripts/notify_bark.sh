#!/bin/bash
# Codex Bark 通知 Hook 脚本
# 读取 Codex 通过 stdin 传入的 JSON payload，向 iOS Bark 发送推送通知
#
# 用法（在 .codex/config.toml 中配置）:
#   [[hooks.stop]]
#   command = ["bash", "/path/to/notify_bark.sh"]
#   async = true
#
#   [[hooks.notification]]
#   command = ["bash", "/path/to/notify_bark.sh"]
#   async = true
#
# 配置文件 (~/.codex/codex-notification.toml):
#   bark_url = "https://api.day.app/your-key"
#   bark_enabled = true
#   bark_group = "Codex"
#   bark_sound = "bell"
#
# 获取 Bark: https://github.com/Finb/Bark

# ─── JSON 解析工具 ────────────────────────────────────────────────────────────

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
        echo "$json" | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | sed 's/.*":[[:space:]]*"\(.*\)"/\1/' | head -1
    fi
}

# ─── 配置加载 ─────────────────────────────────────────────────────────────────

load_config() {
    local config_file=""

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

    NOTIFY_TITLE="$title"
    NOTIFY_MESSAGE="$message"
}

# ─── URL 编码 ─────────────────────────────────────────────────────────────────

urlencode() {
    local string="$1"
    if command -v python3 &>/dev/null; then
        python3 -c "import urllib.parse; print(urllib.parse.quote('$string', safe=''))"
    elif command -v python &>/dev/null; then
        python -c "import urllib; print(urllib.quote('$string', safe=''))"
    else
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

# ─── Bark 推送 ────────────────────────────────────────────────────────────────

send_bark() {
    local bark_url="$1"
    local title="$2"
    local message="$3"
    local group="$4"
    local sound="$5"

    bark_url="${bark_url%/}"  # 去掉末尾斜杠

    local encoded_title
    encoded_title="$(urlencode "$title")"

    local url
    if [ -n "$message" ]; then
        local encoded_message
        encoded_message="$(urlencode "$message")"
        url="${bark_url}/${encoded_title}/${encoded_message}"
    else
        url="${bark_url}/${encoded_title}"
    fi

    # 查询参数
    local params=""
    [ -n "$group" ] && params="${params}group=$(urlencode "$group")&"
    [ -n "$sound" ] && params="${params}sound=$(urlencode "$sound")&"
    params="${params%&}"
    [ -n "$params" ] && url="${url}?${params}"

    local http_code
    http_code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "$url")"

    if [ "$http_code" = "200" ]; then
        echo "[codex-notify] Bark 推送成功: $title" >&2
        return 0
    else
        echo "[codex-notify] Bark 推送失败: HTTP $http_code" >&2
        return 1
    fi
}

# ─── 主逻辑 ───────────────────────────────────────────────────────────────────

main() {
    local payload
    payload="$(cat)"

    local config_file
    config_file="$(load_config)"

    local bark_url
    bark_url="$(get_config_value "$config_file" "bark_url")"
    local enabled
    enabled="$(get_config_value "$config_file" "bark_enabled")"
    local group
    group="$(get_config_value "$config_file" "bark_group")"
    local sound
    sound="$(get_config_value "$config_file" "bark_sound")"

    [ -z "$enabled" ] && enabled="true"
    [ -z "$group" ] && group="Codex"

    if [ -z "$bark_url" ] || [ "$enabled" = "false" ] || [ "$enabled" = "0" ] || [ "$enabled" = "no" ]; then
        echo "{}"
        exit 0
    fi

    parse_payload "$payload"

    send_bark "$bark_url" "$NOTIFY_TITLE" "$NOTIFY_MESSAGE" "$group" "$sound"

    echo "{}"
}

main
