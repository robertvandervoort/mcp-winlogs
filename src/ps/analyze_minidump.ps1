param(
    [Parameter(Mandatory = $true)]
    [string]$DumpPath,

    [string]$LogPath,

    [string]$SymbolsRoot,

    [switch]$AsJson,

    [int]$TimeoutSeconds = 600
)

$ErrorActionPreference = 'Stop'

if (-not $SymbolsRoot -or [string]::IsNullOrWhiteSpace($SymbolsRoot)) {
    $SymbolsRoot = 'C:\symbols'
}

function Write-VerboseLine {
    param([string]$msg)
    Write-Host "[analyze_minidump] $msg"
}

function Invoke-WindbgAnalysis {
    param(
        [string]$dump,
        [string]$log,
        [string]$symbolsRoot,
        [int]$timeoutSec
    )

    $windbg = Get-Command windbgx -ErrorAction SilentlyContinue
    if (-not $windbg) {
        throw "WinDbgX (windbgx) not found in PATH. Install WinDbg (Preview) from Microsoft Store or add to PATH."
    }

    $cmds = ('.symfix; .sympath+ srv*{0}*https://msdl.microsoft.com/download/symbols; .reload /f; .logopen /t "{1}"; !analyze -v; .ecxr; kv; lmtn; .logclose; q' -f $symbolsRoot, $log)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $windbg.Source
    $psi.Arguments = ('-QY -z "{0}" -c "{1}"' -f $dump, $cmds)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $proc = [System.Diagnostics.Process]::Start($psi)
    if (-not $proc) {
        throw "Failed to start windbgx"
    }

    $deadline = (Get-Date).AddSeconds($timeoutSec)
    while (-not $proc.HasExited -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 200
    }
    if (-not $proc.HasExited) {
        try { $proc.Kill() } catch {}
        throw "windbgx timed out after $timeoutSec seconds"
    }

    # windbgx may exit before the log is fully flushed; wait briefly for the log file to appear
    $tries = 40
    while ($tries -gt 0 -and -not (Test-Path -LiteralPath $log)) {
        Start-Sleep -Milliseconds 250
        $tries--
    }
    if (-not (Test-Path -LiteralPath $log)) {
        throw "Analysis log not found: $log"
    }
}

function Get-WindbgLogSummary {
    param([string]$log)

    $text = Get-Content -LiteralPath $log -ErrorAction Stop
    $join = $text -join "`n"

    $obj = [ordered]@{}
    $obj.dump_log = $log

    # Extract common fields
    $obj.bugcheck = ($join | Select-String -Pattern "(?m)^BugCheck\s+([0-9A-Fx]+)\s*\(([^\)]*)\)").Matches | ForEach-Object { $_.Groups[0].Value } | Select-Object -First 1
    $obj.probably_caused_by = ($join | Select-String -Pattern "(?m)^Probably caused by\s*:\s*(.+)$").Matches | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -First 1
    $obj.module_name = ($join | Select-String -Pattern "(?m)^MODULE_NAME\s+(.+)$").Matches | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -First 1
    $obj.image_name = ($join | Select-String -Pattern "(?m)^IMAGE_NAME\s+(.+)$").Matches | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -First 1
    $obj.failure_bucket_id = ($join | Select-String -Pattern "(?m)^FAILURE_BUCKET_ID\s+(.+)$").Matches | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -First 1
    $obj.process_name = ($join | Select-String -Pattern "(?m)^PROCESS_NAME\s+(.+)$").Matches | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -First 1
    $obj.exception_code = ($join | Select-String -Pattern "(?m)^EXCEPTION_CODE\s*:\s*\(([^\)]*)\)\s*([0-9A-Fx]+)").Matches | ForEach-Object { $_.Groups[2].Value.Trim() } | Select-Object -First 1
    $obj.exception_address = ($join | Select-String -Pattern "(?m)^EXCEPTION_ADDRESS\s*:\s*([0-9A-Fx`]+)").Matches | ForEach-Object { $_.Groups[1].Value.Trim('`') } | Select-Object -First 1

    # Provide a short summary line
    $obj.summary = ($obj.bugcheck, $obj.probably_caused_by | Where-Object { $_ }) -join ' | '

    # Include last lines for context
    $obj.tail = (Get-Content -LiteralPath $log -Tail 60) -join "`n"

    return [pscustomobject]$obj
}

try {
    if (-not (Test-Path -LiteralPath $DumpPath)) {
        throw "Dump not found: $DumpPath"
    }

    $DumpPath = (Resolve-Path -LiteralPath $DumpPath).Path
    if (-not $LogPath) {
        $ts = Get-Date -Format 'yyyyMMdd-HHmmss'
        $outDir = Join-Path -Path (Split-Path -Path $DumpPath -Parent) -ChildPath 'analysis'
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $LogPath = Join-Path -Path $outDir -ChildPath ("windbg-" + $ts + ".txt")
    } else {
        $lpDir = Split-Path -Path $LogPath -Parent
        if ($lpDir -and -not (Test-Path -LiteralPath $lpDir)) { New-Item -ItemType Directory -Force -Path $lpDir | Out-Null }
    }

    Invoke-WindbgAnalysis -dump $DumpPath -log $LogPath -symbolsRoot $SymbolsRoot -timeoutSec $TimeoutSeconds
    $parsed = Get-WindbgLogSummary -log $LogPath

    if ($AsJson) {
        $parsed | ConvertTo-Json -Compress -Depth 5
    } else {
        Write-Host "Dump: $DumpPath"
        Write-Host "Log : $LogPath"
        if ($parsed.bugcheck) { Write-Host "BugCheck: $($parsed.bugcheck)" }
        if ($parsed.exception_code) { Write-Host "Exception: $($parsed.exception_code) at $($parsed.exception_address)" }
        if ($parsed.probably_caused_by) { Write-Host "Probably caused by: $($parsed.probably_caused_by)" }
        if ($parsed.module_name) { Write-Host "Module: $($parsed.module_name)  Image: $($parsed.image_name)" }
        if ($parsed.failure_bucket_id) { Write-Host "Failure bucket: $($parsed.failure_bucket_id)" }
        if ($parsed.process_name) { Write-Host "Process: $($parsed.process_name)" }
        Write-Host "\nTail of log:\n$($parsed.tail)"
    }
} catch {
    $err = $_.Exception.Message
    if ($AsJson) {
        @{ error = $err } | ConvertTo-Json -Compress
    } else {
        Write-Error $err
        exit 1
    }
}


