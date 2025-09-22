## WinLog — Windows Diagnostics MCP Server

Troubleshoot Windows faster with an MCP server that exposes high‑signal tools over a simple API and a local frontend. WinLog wraps authoritative PowerShell queries (`Get-WinEvent`) behind a lightweight Python MCP server and returns normalized JSON that’s easy for LLMs to reason over.

Last updated: 2025-09-22T13:26:46.9324815-05:00

### Highlights
- **retrieve-logs**: Pull events from `Application`, `System`, `Security`, `Setup`, or `Forwarded Events` between two datetimes.
- **find-reboots**: Identify reboot/shutdown/power-loss events and return the last timestamp in range.
- **diagnose-bsod**: Locate the last BSOD, return the 5 minutes of context before it and 1 minute after the subsequent reboot.
- **Normalized output**: JSON Lines per event for optimal LLM ingestion.
- **Local frontend (FastMCP)**: Opens on `http://localhost:50000` for quick, manual inspection.

### Why PowerShell + Python MCP?
- PowerShell provides first‑class access to Windows Event Logs with precise filters and full fidelity.
- Python offers a compact MCP server that validates inputs, invokes scripts, and serves results to tools/clients.

### Project structure
```
.
├─ README.md
├─ .gitignore
├─ .dockerignore
├─ Dockerfile
├─ docker-compose.yml
├─ clients/
│  ├─ cursor.mcp.json          # Example MCP client config (Cursor)
│  └─ claude.mcp.json          # Example MCP client config (Claude Desktop)
├─ postman/
│  ├─ WinLog.postman_collection.json
│  └─ WinLog.local.postman_environment.json
├─ scripts/
│  ├─ start.bat                # Start stdio adapter (venv)
│  ├─ install.bat              # Install service via NSSM
│  ├─ stop.bat                 # Stop service
│  └─ uninstall.bat            # Remove service
└─ src/
   ├─ winlog_server.py        # Python MCP server (FastMCP) on port 50000
   ├─ winlog_stdio.py         # MCP stdio adapter
   └─ ps/
      ├─ retrieve-logs.ps1    # Emits JSONL
      ├─ find-reboots.ps1     # Emits JSON/JSONL
      └─ diagnose-bsod.ps1    # Emits JSON/JSONL window around BSOD
```

### Prerequisites
- Windows 10/11 or Windows Server 2019+
- Administrator privileges for full log access
- PowerShell 7 (pwsh)
- Python 3.11+

### Normalized event shape (JSONL)
Each line is one event. Timestamps use ISO 8601 with timezone offset or Z.
```json
{"timestamp_iso":"2025-09-21T22:34:28.4778330-05:00","log_name":"System","event_id":6008,"level":"Error","provider":"EventLog","computer":"HOST","user":"NT AUTHORITY\\SYSTEM","message":"The previous system shutdown was unexpected.","xml":"<Event>…</Event>"}
```

### Tool interfaces
- retrieve-logs(log_name, start_time, end_time) → JSONL of events in range
- find-reboots(log_name, start_time, end_time) → ISO 8601 timestamp of last reboot‑related event in range
- diagnose-bsod() → JSONL: 5 minutes before last BSOD, BSOD event, and 1 minute after subsequent reboot

Recommended datetime format for inputs: ISO 8601, e.g. `2025-09-21T22:34:28Z` or with local offset.

### Running locally
1) Create and activate a virtual environment, then install dependencies:
```powershell
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

2) Start the HTTP frontend:
```powershell
py src\winlog_server.py
```

3) Open the frontend:
`http://localhost:50000`

4) Start the MCP stdio adapter (for MCP-native clients):
```powershell
py src\winlog_stdio.py
```

### Verify quickly
- HTTP health:
```powershell
Invoke-WebRequest http://127.0.0.1:50000/health | Select-Object -Expand Content
```
- Retrieve logs (Postman or curl):
```powershell
curl -X POST http://127.0.0.1:50000/tools/retrieve-logs -H "Content-Type: application/json" -d '{"log_name":"System","start_time":"2025-09-21T00:00:00Z","end_time":"2025-09-22T23:59:59Z","max_events":5}'
```
- Stdio smoke test (prints JSON/NDJSON to console):
```powershell
python src\winlog_stdio.py
# then use an MCP client (Cursor/Claude) to connect; see MCP client configurations below
```

### PowerShell script behaviors
- `retrieve-logs.ps1` uses `Get-WinEvent -FilterHashtable` or XPath for time windows and emits JSONL.
- `find-reboots.ps1` queries `System` log for Event IDs 6005, 6006, 6008, 1074, 41 and returns the last timestamp (or a structured “not found”).
- `diagnose-bsod.ps1` finds last WER BugCheck (1001) and returns a window: [t-5m, t+1m] as JSONL.

### Running at startup (as a background service)
Pick one of the supported approaches.

1) Task Scheduler (simple, built‑in)
```powershell
# Run at boot as LocalSystem with highest privileges
schtasks /Create /TN "WinLog MCP" /SC ONSTART /RL HIGHEST /RU SYSTEM ^
 /TR "\"%cd%\.venv\Scripts\python.exe\" \"%cd%\src\winlog_server.py\""

# To start now / stop / delete
schtasks /Run /TN "WinLog MCP"
schtasks /End /TN "WinLog MCP"
schtasks /Delete /F /TN "WinLog MCP"
```

Quick commands (Task Scheduler):
```powershell
# HTTP server at login for current user
$task = New-ScheduledTaskAction -Execute "%cd%\.venv\Scripts\python.exe" -Argument "\"%cd%\src\winlog_server.py\""
cRegister-ScheduledTask -TaskName "WinLog-HTTP-User" -Action $task -Trigger (New-ScheduledTaskTrigger -AtLogOn) -Description "WinLog HTTP on login" -RunLevel Highest

# Stdio adapter at boot as SYSTEM
$action = New-ScheduledTaskAction -Execute "%cd%\.venv\Scripts\python.exe" -Argument "\"%cd%\src\winlog_stdio.py\""
Register-ScheduledTask -TaskName "WinLog-STDIO-Boot" -Action $action -Trigger (New-ScheduledTaskTrigger -AtStartup) -RunLevel Highest -User SYSTEM
```

2) NSSM (Windows service wrapper) — HTTP or stdio
```powershell
# Install NSSM (example via Chocolatey)
choco install nssm -y

# HTTP service
nssm install WinLog-MCP "%cd%\.venv\Scripts\python.exe" "%cd%\src\winlog_server.py"
nssm set WinLog-MCP AppDirectory "%cd%"
nssm set WinLog-MCP Start SERVICE_AUTO_START

# Control
sc start WinLog-MCP
sc stop WinLog-MCP
sc delete WinLog-MCP

# stdio service
nssm install WinLog-MCP-STDIO "%cd%\.venv\Scripts\python.exe" "%cd%\src\winlog_stdio.py"
nssm set WinLog-MCP-STDIO AppDirectory "%cd%"
nssm set WinLog-MCP-STDIO Start SERVICE_AUTO_START
nssm set WinLog-MCP-STDIO AppEnvironmentExtra WINLOG_PS=pwsh;PYTHONUNBUFFERED=1
sc start WinLog-MCP-STDIO
sc stop WinLog-MCP-STDIO
sc delete WinLog-MCP-STDIO
```

3) WinSW (alternative wrapper)
Create a `winsw.xml` alongside `winsw.exe` pointing to your python and script; install with `winsw install`.

Notes
- Ensure the service account has permission to read the desired logs.
- Open or adjust local firewall if you need to reach `localhost:50000` from other hosts.

### Security and redaction
- Events may contain usernames, paths, IPs. Redaction can be enabled at the script layer before emission.
- Run with the least privilege needed for your scenario.

### Troubleshooting
- “Access is denied” → Run elevated or use an account with Event Log rights.
- No events returned → Check time window and `log_name`. Verify service account permissions.
- Port already in use → Change server port with an environment variable or CLI flag.
- Postman shows multiple lines → NDJSON streaming: each line is one JSON object.
- Stdio adapter fails to find PowerShell → set `WINLOG_PS=pwsh` or `WINLOG_PS=powershell` in the environment.

### MCP client configurations
- Cursor: copy `clients/cursor.mcp.json` into your Cursor MCP settings (or merge the `mcpServers.WinLog` block).
- Claude Desktop: copy `clients/claude.mcp.json` into the MCP settings (or merge the block).

Both configs assume a local venv at `.venv` and run `src\winlog_stdio.py` via `python` in that venv.

### License
MIT License.


