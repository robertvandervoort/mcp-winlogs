param(
    [Parameter(Mandatory=$true)][string]$LogName,
    [Parameter(Mandatory=$true)][string]$StartTime,
    [Parameter(Mandatory=$true)][string]$EndTime,
    [int]$MaxEvents
)

$ErrorActionPreference = 'Stop'

function Convert-EventToJsonLine {
    param($Evt)
    $obj = [PSCustomObject]@{
        timestamp_iso = $Evt.TimeCreated.ToString("o")
        log_name      = $Evt.LogName
        event_id      = $Evt.Id
        level         = $Evt.LevelDisplayName
        provider      = $Evt.ProviderName
        computer      = $Evt.MachineName
        user          = $Evt.UserId
        message       = $Evt.Message
        xml           = $Evt.ToXml()
    }
    $obj | ConvertTo-Json -Compress -Depth 5
}

try {
    $filter = @{ LogName = $LogName; StartTime = [datetime]::Parse($StartTime); EndTime = [datetime]::Parse($EndTime) }
    if ($MaxEvents -gt 0) {
        Get-WinEvent -FilterHashtable $filter -ErrorAction Stop | Select-Object -First $MaxEvents | ForEach-Object { Convert-EventToJsonLine $_ }
    } else {
        Get-WinEvent -FilterHashtable $filter -ErrorAction Stop | ForEach-Object { Convert-EventToJsonLine $_ }
    }
} catch {
    Write-Output (ConvertTo-Json -Compress @{ error = $_.Exception.Message })
    exit 1
}


