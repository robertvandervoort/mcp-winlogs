param(
    [Parameter(Mandatory=$true)][string]$LogName,
    [Parameter(Mandatory=$true)][string]$StartTime,
    [Parameter(Mandatory=$true)][string]$EndTime
)

$ErrorActionPreference = 'Stop'

try {
    $filter = @{ LogName = $LogName; StartTime = [datetime]::Parse($StartTime); EndTime = [datetime]::Parse($EndTime) }
    $ids = 6005,6006,6008,1074,41
    $events = Get-WinEvent -FilterHashtable $filter -ErrorAction Stop | Where-Object { $ids -contains $_.Id } | Sort-Object TimeCreated
    if (-not $events -or $events.Count -eq 0) {
        $out = @{ last_reboot_timestamp = $null; matched_events = 0 }
        ($out | ConvertTo-Json -Compress)
        exit 0
    }
    $last = $events[-1]
    $out = @{ last_reboot_timestamp = $last.TimeCreated.ToString('o'); matched_events = $events.Count }
    ($out | ConvertTo-Json -Compress)
} catch {
    Write-Output (ConvertTo-Json -Compress @{ error = $_.Exception.Message })
    exit 1
}




