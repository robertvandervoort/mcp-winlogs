## WinLog — Project Plan

Last updated: 2025-09-22T09:05:52.7175388-05:00

### Goals
- Deliver a Windows‑native diagnostics MCP server exposing three tools via a Python wrapper and PowerShell scripts.
- Optimize outputs for LLM reasoning via normalized JSON Lines.
- Provide a simple local frontend (FastMCP) on http://localhost:50000.
- Support running automatically at boot (service/agent setup).

### Non‑Goals (v0)
- Containerization (Linux/WSL) for production use.
- Remote host collection (WinRM/CIM) — plan as a follow‑up.
- Deep security event analytics; we will return raw normalized events and minimal derived signals.

### Deliverables
- Python MCP server: `src/winlog_server.py` with three tools registered.
- PowerShell scripts in `src/ps/`:
  - `retrieve-logs.ps1`
  - `find-reboots.ps1`
  - `diagnose-bsod.ps1`
- Normalization schema and examples.
- README with install, usage, and Windows service options (Task Scheduler/NSSM/WinSW).

### Architecture
- Frontend: FastMCP UI on localhost:50000.
- MCP server: Python 3.11, invokes PowerShell 7 (`pwsh`) via subprocess.
- Data collection: PowerShell `Get-WinEvent` using `-FilterHashtable` or XPath.
- Output: JSON Lines (one event per line), streamed back to the caller.

Data flow
1) Client/LLM calls MCP tool
2) Python validates params → spawns PowerShell script
3) PowerShell queries Windows Event Log → writes JSONL to stdout
4) Python returns streamed/aggregated results → FastMCP UI displays when used interactively

### Tool Specifications
- retrieve-logs(log_name, start_time, end_time) → JSONL
  - `log_name`: `Application|System|Security|Setup|Forwarded Events`
  - `start_time`, `end_time`: ISO 8601 (`2025-09-21T22:34:28Z` or with offset)
  - Optional (future): `max_events`, `event_ids`, `providers`, `level`
- find-reboots(log_name, start_time, end_time) → JSON object
  - Returns: `{ "last_reboot_timestamp": string|null, "matched_events": number }`
  - Event IDs scanned (System): `6005, 6006, 6008, 1074, 41`
- diagnose-bsod() → JSONL
  - Find last BSOD (e.g., WER 1001 BugCheck). Window: `[t-5m, t+1m]` around the BSOD and subsequent reboot.
  - If not found: return a single JSON object `{ "bsod_found": false }`.

### Normalization Schema (per event)
```json
{
  "timestamp_iso": "2025-09-21T22:34:28.4778330-05:00",
  "log_name": "System",
  "event_id": 6008,
  "level": "Information|Warning|Error|Critical|Verbose",
  "provider": "EventLog",
  "computer": "HOSTNAME",
  "user": "DOMAIN\\User" ,
  "message": "text…",
  "xml": "<Event>…</Event>"
}
```

### Security & Privacy
- Run with least privilege; some logs (e.g., Security) may require elevated rights.
- Optional redaction (usernames, IPs, paths) can be applied in PowerShell before emission.
- No telemetry; all processing local.

### Operations
- Service/Auto‑start options (documented in README):
  - Task Scheduler (ONSTART, LocalSystem, highest)
  - NSSM service wrapper
  - WinSW wrapper
- Logging: Python logs to file (rotating) and stderr; PowerShell can append to a file on error.

### Testing Strategy
- Unit tests: parameter validation, time window parsing, schema validation.
- Integration tests: mock PowerShell calls; optional golden samples from exported EVTX to JSON.
- Manual tests: generate synthetic events, validate filters and counts.

### Milestones
1. Planning docs (this file + README)
2. Repo scaffolding (folders, placeholder scripts, server skeleton)
3. Implement `retrieve-logs` (+ basic schema tests)
4. Implement `find-reboots` (IDs 6005/6006/6008/1074/41)
5. Implement `diagnose-bsod` (WER 1001 + window collection)
6. FastMCP UI wiring (port 50000) and UX polish
7. Service setup samples (Task Scheduler/NSSM/WinSW) verified
8. v0.1.0 release: tagged with changelog

### Risks & Mitigations
- Permissions: document elevation requirements; detect and warn in UI.
- Performance on large ranges: add optional `max_events`, page by time slices, stream outputs.
- Time zone confusion: require ISO 8601; echo effective range in results.
- Provider variance: expose raw XML in addition to parsed fields to preserve fidelity.

### Backlog
- Remote collection via WinRM/CIM (`-ComputerName`, `New-CimSession`).
- Additional tools: service crashes, driver install/uninstall history, disk/SMART warnings.
- Saved queries (prebuilt filters) and quick insights.
- Export bundles (JSONL + summary) for sharing with support teams.




