#!/bin/bash
# Codex 通知 Hook 脚本（合并版）
# 同时支持微信和 Bark 推送，根据配置文件决定启用哪种方式
#
# 用法（在 .codex/config.toml 中配置，只需挂这一个脚本）:
#   [[hooks.stop]]
#   command = ["bash", "/path/to/notify.sh"]
#   async = true
#
#   [[hooks.notification]]
#   command = ["bash", "/path/to/notify.sh"]
#   async = true
#
#   [[hooks.task_completed]]
#   command = ["bash", "/path/to/notify.sh"]
#   async = true
#
# 配置文件路径（任选其一）:
#   ~/.codex/codex-notification.toml         # 用户级（推荐）
#   ./.codex/codex-notification.toml         # 项目级（优先）
#
# 配置文件示例见 codex-notification.toml.example

# ─── JSON 解析 ────────────────────────────────────────────────────────────────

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
    # 项目级配置优先
    local cwd
    cwd="$(pwd)"
    for _ in 1 2 3 4 5 6 7 8; do
        if [ -f "$cwd/.codex/codex-notification.toml" ]; then
            echo "$cwd/.codex/codex-notification.toml"
            return
        fi
        local parent
        parent="$(dirname "$cwd")"
        [ "$parent" = "$cwd" ] && break
        cwd="$parent"
    done

    # 用户级配置
    if [ -f "$HOME/.codex/codex-notification.toml" ]; then
        echo "$HOME/.codex/codex-notification.toml"
        return
    fi

    echo ""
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

    NOTIFY_TITLE=""
    NOTIFY_MESSAGE=""

    case "$event" in
        Notification)
            NOTIFY_TITLE="$(json_get "$payload" "title")"
            NOTIFY_MESSAGE="$(json_get "$payload" "message")"
            [ -z "$NOTIFY_TITLE" ] && NOTIFY_TITLE="Codex"
            ;;
        Stop)
            NOTIFY_TITLE="Codex 任务完成"
            NOTIFY_MESSAGE="$(json_get "$payload" "last_assistant_message")"
            if [ ${#NOTIFY_MESSAGE} -gt 200 ]; then
                NOTIFY_MESSAGE="${NOTIFY_MESSAGE: -200}"
            fi
            ;;
        TaskCompleted)
            NOTIFY_TITLE="$(json_get "$payload" "task_subject")"
            NOTIFY_MESSAGE="$(json_get "$payload" "task_description")"
            local teammate
            teammate="$(json_get "$payload" "teammate_name")"
            [ -z "$NOTIFY_TITLE" ] && NOTIFY_TITLE="任务完成"
            [ -n "$teammate" ] && NOTIFY_MESSAGE="[$teammate] $NOTIFY_MESSAGE"
            ;;
        SessionStart)
            NOTIFY_TITLE="Codex 会话开始"
            NOTIFY_MESSAGE="$(json_get "$payload" "source")"
            ;;
        SessionEnd)
            NOTIFY_TITLE="Codex 会话结束"
            NOTIFY_MESSAGE="$(json_get "$payload" "reason")"
            ;;
        *)
            NOTIFY_TITLE="Codex 通知"
            NOTIFY_MESSAGE=""
            ;;
    esac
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

# ─── 微信推送 ─────────────────────────────────────────────────────────────────

send_wechat() {
    local token="$1"
    local title="$2"
    local desp="$3"

    local url
    url="https://wx.xtuis.cn/${token}.send?text=$(urlencode "$title")"
    [ -n "$desp" ] && url="${url}&desp=$(urlencode "$desp")"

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

# ─── Bark 推送 ────────────────────────────────────────────────────────────────

send_bark() {
    local bark_url="$1"
    local title="$2"
    local message="$3"
    local group="$4"
    local sound="$5"

    bark_url="${bark_url%/}"

    local url
    if [ -n "$message" ]; then
        url="${bark_url}/$(urlencode "$title")/$(urlencode "$message")"
    else
        url="${bark_url}/$(urlencode "$title")"
    fi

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

    parse_payload "$payload"

    local sent=false

    # 微信推送
    local wechat_token
    wechat_token="$(get_config_value "$config_file" "wechat_token")"
    local wechat_enabled
    wechat_enabled="$(get_config_value "$config_file" "wechat_enabled")"
    [ -z "$wechat_enabled" ] && wechat_enabled="true"

    if [ -n "$wechat_token" ] && [ "$wechat_enabled" != "false" ] && [ "$wechat_enabled" != "0" ] && [ "$wechat_enabled" != "no" ]; then
        send_wechat "$wechat_token" "$NOTIFY_TITLE" "$NOTIFY_MESSAGE" && sent=true
    fi

    # Bark 推送
    local bark_url
    bark_url="$(get_config_value "$config_file" "bark_url")"
    local bark_enabled
    bark_enabled="$(get_config_value "$config_file" "bark_enabled")"
    local bark_group
    bark_group="$(get_config_value "$config_file" "bark_group")"
    local bark_sound
    bark_sound="$(get_config_value "$config_file" "bark_sound")"
    [ -z "$bark_enabled" ] && bark_enabled="true"
    [ -z "$bark_group" ] && bark_group="Codex"

    if [ -n "$bark_url" ] && [ "$bark_enabled" != "false" ] && [ "$bark_enabled" != "0" ] && [ "$bark_enabled" != "no" ]; then
        send_bark "$bark_url" "$NOTIFY_TITLE" "$NOTIFY_MESSAGE" "$bark_group" "$bark_sound" && sent=true
    fi

    if [ "$sent" = "false" ] && [ -z "$wechat_token" ] && [ -z "$bark_url" ]; then
        echo "[codex-notify] 未配置通知方式，请创建 ~/.codex/codex-notification.toml" >&2
    fi

    # 返回空 JSON，不阻塞 Codex
    echo "{}"
}

main
