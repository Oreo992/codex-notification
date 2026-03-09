# Codex 通知 Hook 脚本（Windows PowerShell 合并版）
# 同时支持微信和 Bark 推送，根据配置文件决定启用哪种方式
#
# 用法（在 .codex/config.toml 中配置，只需挂这一个脚本）:
#   [[hooks.stop]]
#   command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:/path/to/notify.ps1"]
#   async = true
#
#   [[hooks.notification]]
#   command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:/path/to/notify.ps1"]
#   async = true
#
#   [[hooks.task_completed]]
#   command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "C:/path/to/notify.ps1"]
#   async = true
#
# 配置文件路径（任选其一）:
#   $HOME\.codex\codex-notification.toml         # 用户级（推荐）
#   .\.codex\codex-notification.toml             # 项目级（优先）

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8

# ─── 配置加载 ─────────────────────────────────────────────────────────────────

function Load-Config {
    $configFile = $null

    # 项目级配置（向上查找 .codex 目录）
    $cwd = Get-Location
    for ($i = 0; $i -lt 8; $i++) {
        $candidate = Join-Path $cwd ".codex\codex-notification.toml"
        if (Test-Path $candidate) {
            $configFile = $candidate
            break
        }
        $parent = Split-Path $cwd -Parent
        if ($parent -eq $cwd) { break }
        $cwd = $parent
    }

    # 用户级配置
    if (-not $configFile) {
        $userConfig = Join-Path $HOME ".codex\codex-notification.toml"
        if (Test-Path $userConfig) {
            $configFile = $userConfig
        }
    }

    $config = @{}
    if ($configFile) {
        Get-Content $configFile -Encoding UTF8 | ForEach-Object {
            $line = $_.Trim()
            if ($line -and -not $line.StartsWith('#') -and $line -match '^(\w+)\s*=\s*(.+)$') {
                $key = $matches[1].Trim()
                $value = $matches[2].Trim().Trim('"').Trim("'")
                $config[$key] = $value
            }
        }
    }

    return $config
}

# ─── Payload 解析 ─────────────────────────────────────────────────────────────

function Parse-Payload {
    param([object]$Payload)

    $event = $Payload.hook_event_name

    switch ($event) {
        'Notification' {
            $title = if ($Payload.title) { $Payload.title } else { 'Codex' }
            $message = if ($Payload.message) { $Payload.message } else { '' }
        }
        'Stop' {
            $title = 'Codex 任务完成'
            $lastMsg = if ($Payload.last_assistant_message) { $Payload.last_assistant_message } else { '' }
            # 截取最后 200 个字符
            $message = if ($lastMsg.Length -gt 200) { $lastMsg.Substring($lastMsg.Length - 200) } else { $lastMsg }
        }
        'TaskCompleted' {
            $title = if ($Payload.task_subject) { $Payload.task_subject } else { '任务完成' }
            $message = if ($Payload.task_description) { $Payload.task_description } else { '' }
            $teammate = if ($Payload.teammate_name) { $Payload.teammate_name } else { '' }
            if ($teammate) { $message = "[$teammate] $message" }
        }
        'SessionStart' {
            $title = 'Codex 会话开始'
            $message = if ($Payload.source) { $Payload.source } else { '' }
        }
        'SessionEnd' {
            $title = 'Codex 会话结束'
            $message = if ($Payload.reason) { $Payload.reason } else { '' }
        }
        default {
            $title = 'Codex 通知'
            $message = ''
        }
    }

    return @{ Title = $title.Trim(); Message = $message.Trim() }
}

# ─── 微信推送 ─────────────────────────────────────────────────────────────────

function Send-Wechat {
    param([string]$Token, [string]$Title, [string]$Desp)

    $baseUrl = "https://wx.xtuis.cn/$Token.send"
    $params = @("text=$([System.Uri]::EscapeDataString($Title))")
    if ($Desp) {
        $params += "desp=$([System.Uri]::EscapeDataString($Desp))"
    }
    $url = $baseUrl + '?' + ($params -join '&')

    try {
        $response = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 10
        Write-Host "[codex-notify] 微信推送成功: $Title"
        return $true
    } catch {
        Write-Host "[codex-notify] 微信推送失败: $_"
        return $false
    }
}

# ─── Bark 推送 ────────────────────────────────────────────────────────────────

function Send-Bark {
    param([string]$BarkUrl, [string]$Title, [string]$Message, [string]$Group, [string]$Sound)

    $BarkUrl = $BarkUrl.TrimEnd('/')
    $encodedTitle = [System.Uri]::EscapeDataString($Title)

    if ($Message) {
        $encodedMessage = [System.Uri]::EscapeDataString($Message)
        $url = "$BarkUrl/$encodedTitle/$encodedMessage"
    } else {
        $url = "$BarkUrl/$encodedTitle"
    }

    $queryParams = @()
    if ($Group) { $queryParams += "group=$([System.Uri]::EscapeDataString($Group))" }
    if ($Sound) { $queryParams += "sound=$([System.Uri]::EscapeDataString($Sound))" }
    if ($queryParams) { $url += '?' + ($queryParams -join '&') }

    try {
        $response = Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 10
        Write-Host "[codex-notify] Bark 推送成功: $Title"
        return $true
    } catch {
        Write-Host "[codex-notify] Bark 推送失败: $_"
        return $false
    }
}

# ─── 主逻辑 ───────────────────────────────────────────────────────────────────

# 读取 Codex 传入的 stdin JSON
$rawInput = [Console]::In.ReadToEnd()

try {
    $payload = $rawInput | ConvertFrom-Json
} catch {
    $payload = [PSCustomObject]@{}
}

$config = Load-Config
$parsed = Parse-Payload -Payload $payload

$sent = $false

# 微信推送
$wechatToken = if ($config['wechat_token']) { $config['wechat_token'] } else { '' }
$wechatEnabled = if ($config['wechat_enabled']) { $config['wechat_enabled'] } else { 'true' }

if ($wechatToken -and $wechatEnabled -notin @('false', '0', 'no')) {
    $sent = Send-Wechat -Token $wechatToken -Title $parsed.Title -Desp $parsed.Message
}

# Bark 推送
$barkUrl = if ($config['bark_url']) { $config['bark_url'] } else { '' }
$barkEnabled = if ($config['bark_enabled']) { $config['bark_enabled'] } else { 'true' }
$barkGroup = if ($config['bark_group']) { $config['bark_group'] } else { 'Codex' }
$barkSound = if ($config['bark_sound']) { $config['bark_sound'] } else { '' }

if ($barkUrl -and $barkEnabled -notin @('false', '0', 'no')) {
    $sent = Send-Bark -BarkUrl $barkUrl -Title $parsed.Title -Message $parsed.Message -Group $barkGroup -Sound $barkSound
}

if (-not $sent -and -not $wechatToken -and -not $barkUrl) {
    Write-Host "[codex-notify] 未配置通知方式，请创建 $HOME\.codex\codex-notification.toml"
}

# 返回空 JSON，不阻塞 Codex
Write-Output '{}'
