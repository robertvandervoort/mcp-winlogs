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
    # Find last WER SystemErrorReporting (BugCheck) Event ID 1001
    $bsod = Get-WinEvent -LogName System -FilterXPath "*[System[Provider[@Name='Microsoft-Windows-WER-SystemErrorReporting'] and (EventID=1001)]]" -ErrorAction Stop |
        Sort-Object TimeCreated -Descending | Select-Object -First 1

    if (-not $bsod) {
        Write-Output (ConvertTo-Json -Compress @{ bsod_found = $false })
        exit 0
    }

    $t = $bsod.TimeCreated
    $start = $t.AddMinutes(-5)
    $end = $t.AddMinutes(1)

    # Emit the BSOD event first
    Convert-EventToJsonLine $bsod

    # Then emit the surrounding window from System log
    $filter = @{ LogName = 'System'; StartTime = $start; EndTime = $end }
    Get-WinEvent -FilterHashtable $filter -ErrorAction Stop | Sort-Object TimeCreated | ForEach-Object { Convert-EventToJsonLine $_ }
} catch {
    Write-Output (ConvertTo-Json -Compress @{ error = $_.Exception.Message })
    exit 1
}


