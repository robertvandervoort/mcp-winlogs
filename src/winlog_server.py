"""
WinLog server: FastAPI-based frontend exposing Windows diagnostics tools via PowerShell.

Endpoints (port 50000):
- POST /tools/retrieve-logs
- POST /tools/find-reboots
- POST /tools/diagnose-bsod

This server invokes PowerShell 7 (pwsh) if available, otherwise Windows PowerShell.
"""

from __future__ import annotations

from pathlib import Path
from typing import Generator, Literal, Optional
import json
import shutil
import subprocess

from fastapi import FastAPI, HTTPException
from fastapi.responses import JSONResponse, StreamingResponse, PlainTextResponse
from pydantic import BaseModel, Field


APP_ROOT = Path(__file__).resolve().parent
PS_DIR = APP_ROOT / "ps"


def select_powershell_executable() -> str:
    """Prefer PowerShell 7 (pwsh), fall back to Windows PowerShell."""
    pwsh_path = shutil.which("pwsh")
    if pwsh_path:
        return pwsh_path
    powershell_path = shutil.which("powershell")
    if powershell_path:
        return powershell_path
    # Give a clear error if neither is available
    raise FileNotFoundError("PowerShell not found. Install PowerShell 7 or ensure Windows PowerShell is on PATH.")


POWERSHELL = select_powershell_executable()


class RetrieveLogsRequest(BaseModel):
    log_name: Literal[
        "Application",
        "System",
        "Security",
        "Setup",
        "Forwarded Events",
        "ForwardedEvents",
    ] = Field(description="Windows log name")
    start_time: str = Field(description="Start datetime (ISO 8601)")
    end_time: str = Field(description="End datetime (ISO 8601)")
    max_events: Optional[int] = Field(default=None, ge=1, description="Optional limit for returned events")


class FindRebootsRequest(BaseModel):
    log_name: Literal[
        "Application",
        "System",
        "Security",
        "Setup",
        "Forwarded Events",
        "ForwardedEvents",
    ] = Field(description="Windows log name to scan (typically System)")
    start_time: str = Field(description="Start datetime (ISO 8601)")
    end_time: str = Field(description="End datetime (ISO 8601)")


app = FastAPI(title="WinLog", version="0.1.0")


@app.get("/health")
def health() -> JSONResponse:
    return JSONResponse({"status": "ok"})


def _normalize_log_name(name: str) -> str:
    return "ForwardedEvents" if name in {"Forwarded Events", "ForwardedEvents"} else name


def _stream_ps_script(args: list[str]) -> Generator[bytes, None, None]:
    """Run a PowerShell script and stream stdout lines as bytes (UTF-8)."""
    try:
        process = subprocess.Popen(
            args,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
    except FileNotFoundError as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc

    assert process.stdout is not None
    for line in process.stdout:
        yield line.encode("utf-8")

    # Drain and check errors
    _, stderr = process.communicate()
    if process.returncode != 0:
        # Surface PowerShell errors at the end of the stream
        err = stderr.strip() or f"PowerShell exited with code {process.returncode}"
        yield ("\n" + json.dumps({"error": err}) + "\n").encode("utf-8")


@app.post("/tools/retrieve-logs")
def retrieve_logs(body: RetrieveLogsRequest) -> StreamingResponse:
    log_name = _normalize_log_name(body.log_name)
    script = str(PS_DIR / "retrieve-logs.ps1")
    args = [
        POWERSHELL,
        "-NoProfile",
        "-File",
        script,
        "-LogName",
        log_name,
        "-StartTime",
        body.start_time,
        "-EndTime",
        body.end_time,
    ]
    if body.max_events:
        args.extend(["-MaxEvents", str(body.max_events)])

    return StreamingResponse(_stream_ps_script(args), media_type="application/x-ndjson")


@app.post("/tools/find-reboots")
def find_reboots(body: FindRebootsRequest) -> JSONResponse:
    log_name = _normalize_log_name(body.log_name)
    script = str(PS_DIR / "find-reboots.ps1")
    args = [
        POWERSHELL,
        "-NoProfile",
        "-File",
        script,
        "-LogName",
        log_name,
        "-StartTime",
        body.start_time,
        "-EndTime",
        body.end_time,
    ]

    try:
        result = subprocess.run(args, capture_output=True, text=True, encoding="utf-8")
    except FileNotFoundError as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc

    if result.returncode != 0:
        raise HTTPException(status_code=500, detail=result.stderr.strip() or "PowerShell error")

    try:
        payload = json.loads(result.stdout or "{}")
    except json.JSONDecodeError:
        raise HTTPException(status_code=500, detail="Invalid JSON from PowerShell")

    return JSONResponse(payload)


@app.post("/tools/diagnose-bsod")
def diagnose_bsod() -> StreamingResponse:
    script = str(PS_DIR / "diagnose-bsod.ps1")
    args = [POWERSHELL, "-NoProfile", "-File", script]
    return StreamingResponse(_stream_ps_script(args), media_type="application/x-ndjson")


@app.get("/")
def root() -> PlainTextResponse:
    return PlainTextResponse(
        "WinLog server running. Endpoints: /tools/retrieve-logs, /tools/find-reboots, /tools/diagnose-bsod\n",
        status_code=200,
    )


if __name__ == "__main__":
    # Run the HTTP frontend on port 50000
    import uvicorn

    uvicorn.run("winlog_server:app", host="0.0.0.0", port=50000, reload=False)




