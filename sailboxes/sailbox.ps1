<#
  Sailbox helper. Keeps the API key out of the shell: reads it from opencode.json.

  & .\sailbox.ps1 -Action list
  & .\sailbox.ps1 -Action pause  -Id sb_xxx
  & .\sailbox.ps1 -Action exec   -Id sb_xxx -Command "uname -a"
  & .\sailbox.ps1 -Action spend  -Days 7
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('list', 'get', 'spend', 'pause', 'sleep', 'resume', 'terminate', 'reboot', 'upgrade', 'autosleep', 'wake', 'exec')]
    [string]$Action,

    [string]$Id,
    [string]$Command,
    [int]$Days = 0,
    [int]$Minutes = 300,
    [int]$Timeout = 600,
    [switch]$Off
)

$ErrorActionPreference = 'Stop'

if (-not $Id -and $Action -notin @('list', 'spend')) {
    throw "-Id is required for -Action $Action"
}

$configPath = Join-Path $env:USERPROFILE '.config\opencode\opencode.json'
$key = (Get-Content $configPath -Raw | ConvertFrom-Json).providers.sail.settings.apiKey
if (-not $key) { throw "No Sail apiKey in $configPath" }

$base = 'https://sailbox-api.sailresearch.com/v1'
$headers = @{ Authorization = "Bearer $key" }

function Invoke-Sail {
    param([string]$Method, [string]$Path, [object]$Body)

    $params = @{
        Uri         = "$base$Path"
        Method      = $Method
        Headers     = $headers
        ErrorAction = 'Stop'
    }
    if ($null -ne $Body) {
        $params.ContentType = 'application/json'
        $params.Body = ($Body | ConvertTo-Json -Depth 6 -Compress)
    }

    try {
        return Invoke-RestMethod @params
    }
    catch {
        $ex = $_.Exception
        if ($ex.Response) {
            $reader = New-Object System.IO.StreamReader($ex.Response.GetResponseStream())
            $text = $reader.ReadToEnd()
            throw "HTTP $([int]$ex.Response.StatusCode) on $Method $Path`n$text"
        }
        throw
    }
}

function Resolve-SailboxId {
    param([string]$Value)
    if ($Value -match '^sb_') { return $Value }
    $all = (Invoke-Sail -Method Get -Path '/sailboxes?limit=50').data
    $hit = $all | Where-Object { $_.name -eq $Value }
    if (-not $hit) { throw "No Sailbox named '$Value'" }
    if ($hit.Count -gt 1) { throw "'$Value' matches $($hit.Count) Sailboxes; use the sb_ id" }
    return $hit.sailbox_id
}

if ($Id) { $Id = Resolve-SailboxId $Id }

switch ($Action) {

    'list' {
        $page = Invoke-Sail -Method Get -Path '/sailboxes?limit=50'
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $page.data |
            Select-Object name, sailbox_id, status, size,
                @{ n = 'cpu'; e = { [string]::Format($inv, '{0:N2}', [double]$_.cpu_used_vcpu) } },
                @{ n = 'ram_gib'; e = { [string]::Format($inv, '{0:N1}', ([double]$_.memory_used_bytes / 1GB)) } },
                @{ n = 'disk_gib'; e = { [string]::Format($inv, '{0:N1}', ([double]$_.disk_used_bytes / 1GB)) } },
                @{ n = 'auto_sleep'; e = {
                        if (-not $_.auto_sleep.automatic) { 'off' }
                        elseif ($_.auto_sleep.min_seconds_before_sleep) { "on/$($_.auto_sleep.min_seconds_before_sleep)s" }
                        else { 'on' }
                    } },
                expires_at, created_at |
            Format-Table -AutoSize
        ''
        $live = @($page.data | Where-Object { $_.status -in @('running', 'sleeping', 'paused', 'checkpointing', 'cold-starting', 'resuming') }).Count
        $burning = @($page.data | Where-Object { $_.status -eq 'running' }).Count
        "live: $live | running (billing): $burning | total: $($page.total)"
    }

    'get' {
        Invoke-Sail -Method Get -Path "/sailboxes/$Id" | ConvertTo-Json -Depth 8
    }

    'spend' {
        $query = ''
        if ($Days -gt 0) {
            $from = (Get-Date).ToUniversalTime().AddDays(-$Days).ToString('yyyy-MM-ddTHH:mm:00Z')
            $query = "?from=$from"
        }
        $spend = Invoke-Sail -Method Get -Path "/sailboxes/spend$query"
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $spend.sailboxes |
            Sort-Object cost_usd_nanos -Descending |
            Select-Object sailbox_id,
                @{ n = 'cost_usd'; e = { [string]::Format($inv, '{0:N4}', $_.cost_usd_nanos / 1e9) } },
                @{ n = 'run_h'; e = { [string]::Format($inv, '{0:N1}', $_.running_seconds / 3600) } },
                @{ n = 'vcpu_h'; e = { [string]::Format($inv, '{0:N2}', $_.vcpu_seconds / 3600) } },
                @{ n = 'gib_h'; e = { [string]::Format($inv, '{0:N1}', $_.memory_gib_seconds / 3600) } } |
            Format-Table -AutoSize
        "window:  $($spend.start_at) .. $($spend.end_at)"
        "total:   `$$([string]::Format($inv, '{0:N4}', $spend.cost_usd_nanos / 1e9))"
        "billed:  running $([string]::Format($inv, '{0:N1}', $spend.running_seconds / 3600)) h, $([string]::Format($inv, '{0:N2}', $spend.vcpu_seconds / 3600)) vCPU-h, $([string]::Format($inv, '{0:N1}', $spend.memory_gib_seconds / 3600)) GiB-h"
    }

    'exec' {
        if (-not $Command) { throw "-Command is required for -Action exec" }
        $body = @{ command = $Command; timeout = $Timeout } | ConvertTo-Json -Compress
        $tmp = [System.IO.Path]::GetTempFileName()
        try {
            [System.IO.File]::WriteAllText($tmp, $body, (New-Object System.Text.UTF8Encoding($false)))
            $lines = & curl.exe -s -N -X POST "$base/sailboxes/$Id/exec" `
                -H "Authorization: Bearer $key" `
                -H 'Content-Type: application/json' `
                --data-binary "@$tmp"
        }
        finally {
            Remove-Item $tmp -ErrorAction SilentlyContinue
        }

        $exitCode = $null
        foreach ($line in $lines) {
            if (-not $line.Trim()) { continue }
            $evt = $line | ConvertFrom-Json
            switch ($evt.type) {
                'stdout' { [Console]::Out.Write([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($evt.data))) }
                'stderr' { [Console]::Error.Write([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($evt.data))) }
                'exit' {
                    $exitCode = $evt.return_code
                    if ($evt.status -ne 'succeeded') { "exit: $($evt.status) ($($evt.return_code))" | Write-Host }
                }
                'error' { "error: $($evt.error_code) $($evt.message)" | Write-Host }
                'started' { "exec: $($evt.exec_request_id)" | Write-Host }
            }
        }
        if ($null -ne $exitCode) { exit $exitCode }
    }

    'autosleep' {
        $body = @{
            automatic               = (-not $Off)
            min_seconds_before_sleep = $Minutes
        }
        Invoke-Sail -Method Post -Path "/sailboxes/$Id/auto_sleep" -Body $body | ConvertTo-Json -Depth 6
    }

    'wake' {
        $at = (Get-Date).ToUniversalTime().AddMinutes($Minutes).ToString('yyyy-MM-ddTHH:mm:ssZ')
        Invoke-Sail -Method Post -Path "/sailboxes/$Id/wake_at" -Body @{ wake_at = $at } | ConvertTo-Json -Depth 6
    }

    'resume' {
        $r = Invoke-Sail -Method Post -Path "/sailboxes/$Id/resume"
        $r | Select-Object sailbox_id, status, resume_state, error_message | Format-List
        if ($r.resume_state -notin @('running', 'already_running')) {
            throw "resume_state=$($r.resume_state) $($r.error_message)"
        }
    }

    default {
        $r = Invoke-Sail -Method Post -Path "/sailboxes/$Id/$Action"
        $r | Select-Object sailbox_id, status, error_message | Format-List
    }
}
