[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8

function Get-NotificationConfigPath {
    $cwd = [System.Environment]::CurrentDirectory

    if ($cwd) {
        for ($i = 0; $i -lt 8; $i++) {
            $candidate = Join-Path $cwd ".codex\codex-notification.toml"
            if (Test-Path $candidate) {
                return $candidate
            }

            $parent = Split-Path $cwd -Parent
            if (-not $parent -or $parent -eq $cwd) {
                break
            }
            $cwd = $parent
        }
    }

    $userConfig = Join-Path $HOME ".codex\codex-notification.toml"
    if (Test-Path $userConfig) {
        return $userConfig
    }

    return $null
}

function Load-NotificationConfig {
    $configPath = Get-NotificationConfigPath
    $config = @{}

    if (-not $configPath) {
        return $config
    }

    foreach ($lineText in Get-Content $configPath -Encoding UTF8) {
        $line = $lineText.Trim()
        if (-not $line -or $line.StartsWith("#")) {
            continue
        }

        if ($line -match '^([A-Za-z0-9_]+)\s*=\s*(.+)$') {
            $key = $matches[1]
            $rawValue = $matches[2].Trim()

            if ($rawValue.StartsWith('"') -and $rawValue.EndsWith('"')) {
                $value = $rawValue.Substring(1, $rawValue.Length - 2)
            } elseif ($rawValue.StartsWith("'") -and $rawValue.EndsWith("'")) {
                $value = $rawValue.Substring(1, $rawValue.Length - 2)
            } else {
                $value = $rawValue
            }

            $config[$key] = $value
        }
    }

    return $config
}

function Get-PayloadText {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Payload,
        [string]$PropertyName
    )

    if ($Payload.PSObject.Properties.Name -contains $PropertyName) {
        $value = $Payload.$PropertyName
        if ($null -ne $value) {
            return [string]$value
        }
    }

    return ""
}

function Get-ConfigValue {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [string]$Default = ""
    )

    if ($Config.ContainsKey($Name)) {
        return [string]$Config[$Name]
    }

    return $Default
}

function Test-ConfigBool {
    param(
        [string]$Value,
        [bool]$Default = $false
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $Default
    }

    switch ($Value.Trim().ToLowerInvariant()) {
        "1" { return $true }
        "true" { return $true }
        "yes" { return $true }
        "on" { return $true }
        "0" { return $false }
        "false" { return $false }
        "no" { return $false }
        "off" { return $false }
        default { return $Default }
    }
}

function Parse-Payload {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Payload
    )

    $eventName = Get-PayloadText -Payload $Payload -PropertyName "hook_event_name"

    switch ($eventName) {
        "Notification" {
            $title = Get-PayloadText -Payload $Payload -PropertyName "title"
            if (-not $title) {
                $title = "Codex"
            }
            $message = Get-PayloadText -Payload $Payload -PropertyName "message"
        }
        "Stop" {
            $title = "Codex task completed"
            $message = Get-PayloadText -Payload $Payload -PropertyName "last_assistant_message"
            if ($message.Length -gt 200) {
                $message = $message.Substring($message.Length - 200)
            }
        }
        "TaskCompleted" {
            $title = Get-PayloadText -Payload $Payload -PropertyName "task_subject"
            if (-not $title) {
                $title = "Task completed"
            }
            $message = Get-PayloadText -Payload $Payload -PropertyName "task_description"
            $teammate = Get-PayloadText -Payload $Payload -PropertyName "teammate_name"
            if ($teammate) {
                $message = "[$teammate] $message".Trim()
            }
        }
        "SessionStart" {
            $title = "Codex session started"
            $message = Get-PayloadText -Payload $Payload -PropertyName "source"
        }
        "SessionEnd" {
            $title = "Codex session ended"
            $message = Get-PayloadText -Payload $Payload -PropertyName "reason"
        }
        default {
            $title = "Codex notification"
            $message = ""
        }
    }

    return @{
        Title = $title.Trim()
        Message = $message.Trim()
    }
}

function Show-LocalNotification {
    param(
        [string]$Title,
        [string]$Message,
        [int]$TimeoutMs
    )

    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing

        $notifyIcon = New-Object System.Windows.Forms.NotifyIcon
        $notifyIcon.Icon = [System.Drawing.SystemIcons]::Information
        $notifyIcon.BalloonTipTitle = if ($Title) { $Title } else { "Codex" }
        $notifyIcon.BalloonTipText = if ($Message) { $Message } else { "Codex notification" }
        $notifyIcon.Visible = $true
        $notifyIcon.ShowBalloonTip($TimeoutMs)
        Start-Sleep -Milliseconds ([Math]::Max($TimeoutMs, 3000))
        $notifyIcon.Dispose()
        Write-Host "[codex-notify] Local desktop notification sent: $Title"
        return $true
    } catch {
        Write-Host "[codex-notify] Local desktop notification failed: $($_.Exception.Message)"
        return $false
    }
}

function Send-Wechat {
    param(
        [string]$Token,
        [string]$Title,
        [string]$Body
    )

    $baseUrl = "https://wx.xtuis.cn/$Token.send"
    $params = @("text=$([System.Uri]::EscapeDataString($Title))")
    if ($Body) {
        $params += "desp=$([System.Uri]::EscapeDataString($Body))"
    }
    $url = $baseUrl + "?" + ($params -join "&")

    try {
        Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 10 | Out-Null
        Write-Host "[codex-notify] WeChat notification sent: $Title"
        return $true
    } catch {
        Write-Host "[codex-notify] WeChat notification failed: $($_.Exception.Message)"
        return $false
    }
}

function Send-Bark {
    param(
        [string]$BarkUrl,
        [string]$Title,
        [string]$Message,
        [string]$Group,
        [string]$Sound
    )

    $trimmedUrl = $BarkUrl.TrimEnd("/")
    $encodedTitle = [System.Uri]::EscapeDataString($Title)
    $url = "$trimmedUrl/$encodedTitle"

    if ($Message) {
        $encodedMessage = [System.Uri]::EscapeDataString($Message)
        $url = "$url/$encodedMessage"
    }

    $queryParams = @()
    if ($Group) {
        $queryParams += "group=$([System.Uri]::EscapeDataString($Group))"
    }
    if ($Sound) {
        $queryParams += "sound=$([System.Uri]::EscapeDataString($Sound))"
    }
    if ($queryParams.Count -gt 0) {
        $url += "?" + ($queryParams -join "&")
    }

    try {
        Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 10 | Out-Null
        Write-Host "[codex-notify] Bark notification sent: $Title"
        return $true
    } catch {
        Write-Host "[codex-notify] Bark notification failed: $($_.Exception.Message)"
        return $false
    }
}

$rawInput = [Console]::In.ReadToEnd()

try {
    $payload = if ($rawInput.Trim()) {
        $rawInput | ConvertFrom-Json
    } else {
        [PSCustomObject]@{}
    }
} catch {
    $payload = [PSCustomObject]@{}
}

$config = Load-NotificationConfig
$parsed = Parse-Payload -Payload $payload

$localEnabled = Test-ConfigBool -Value (Get-ConfigValue -Config $config -Name "local_enabled" -Default "true") -Default $true
$localTimeoutMsValue = Get-ConfigValue -Config $config -Name "local_timeout_ms" -Default "5000"
$localTimeoutMs = 5000
[void][int]::TryParse($localTimeoutMsValue, [ref]$localTimeoutMs)
if ($localTimeoutMs -lt 1000) {
    $localTimeoutMs = 1000
}

$wechatToken = Get-ConfigValue -Config $config -Name "wechat_token"
$wechatEnabled = Test-ConfigBool -Value (Get-ConfigValue -Config $config -Name "wechat_enabled" -Default "true") -Default $true
$barkUrl = Get-ConfigValue -Config $config -Name "bark_url"
$barkEnabled = Test-ConfigBool -Value (Get-ConfigValue -Config $config -Name "bark_enabled" -Default "true") -Default $true
$barkGroup = Get-ConfigValue -Config $config -Name "bark_group" -Default "Codex"
$barkSound = Get-ConfigValue -Config $config -Name "bark_sound"

$sent = $false

if ($localEnabled) {
    $sent = (Show-LocalNotification -Title $parsed.Title -Message $parsed.Message -TimeoutMs $localTimeoutMs) -or $sent
}

if ($wechatToken -and $wechatEnabled) {
    $sent = (Send-Wechat -Token $wechatToken -Title $parsed.Title -Body $parsed.Message) -or $sent
}

if ($barkUrl -and $barkEnabled) {
    $sent = (Send-Bark -BarkUrl $barkUrl -Title $parsed.Title -Message $parsed.Message -Group $barkGroup -Sound $barkSound) -or $sent
}

if (-not $sent) {
    Write-Host "[codex-notify] No notification channel succeeded."
}

Write-Output "{}"
