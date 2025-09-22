"""
WinLog MCP stdio adapter.

Exposes three tools over JSON-RPC stdio for MCP-native clients while reusing the existing PowerShell scripts.
"""

from __future__ import annotations

import asyncio
import json
import os
import shutil
import sys
from pathlib import Path
from typing import AsyncGenerator, Literal, Optional

from mcp.server.fastmcp import FastMCP


APP_ROOT = Path(__file__).resolve().parent
PS_DIR = APP_ROOT / "ps"


def select_powershell_executable() -> str:
    # Allow explicit override via environment
    ps_path_env = os.environ.get("WINLOG_PS_PATH")
    if ps_path_env and shutil.which(ps_path_env):
        return ps_path_env

    ps_kind = (os.environ.get("WINLOG_PS") or "").lower().strip()
    if ps_kind in ("pwsh", "powershell"):
        exe = shutil.which(ps_kind)
        if exe:
            return exe

    # Auto-detect, prefer pwsh
    pwsh_path = shutil.which("pwsh")
    if pwsh_path:
        return pwsh_path
    powershell_path = shutil.which("powershell")
    if powershell_path:
        return powershell_path
    raise FileNotFoundError("PowerShell not found on PATH.")


POWERSHELL = select_powershell_executable()


mcp = FastMCP("WinLog")


def _normalize_log_name(name: str) -> str:
    return "ForwardedEvents" if name in {"Forwarded Events", "ForwardedEvents"} else name


@mcp.tool()
async def tool_retrieve_logs(log_name: str, start_time: str, end_time: str, max_events: Optional[int] = None) -> str:
    """Retrieves logs from Windows.

    Args:
        log_name: Windows log name (Application, System, Security, Setup, ForwardedEvents)
        start_time: Start datetime (ISO 8601)
        end_time: End datetime (ISO 8601)
        max_events: Optional limit for returned events
    Returns:
        NDJSON string of events (one JSON object per line), or an error JSON object.
    """
    script = str(PS_DIR / "retrieve-logs.ps1")
    args = [
        POWERSHELL,
        "-NoProfile",
        "-File",
        script,
        "-LogName",
        _normalize_log_name(log_name),
        "-StartTime",
        start_time,
        "-EndTime",
        end_time,
    ]
    if max_events:
        args += ["-MaxEvents", str(max_events)]

    process = await asyncio.create_subprocess_exec(
        *args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE
    )
    out, err = await process.communicate()
    if process.returncode != 0:
        return json.dumps({"error": err.decode("utf-8", "replace").strip()})
    return out.decode("utf-8", "replace")


@mcp.tool()
async def tool_find_reboots(log_name: str, start_time: str, end_time: str) -> str:
    script = str(PS_DIR / "find-reboots.ps1")
    args = [
        POWERSHELL,
        "-NoProfile",
        "-File",
        script,
        "-LogName",
        _normalize_log_name(log_name),
        "-StartTime",
        start_time,
        "-EndTime",
        end_time,
    ]
    process = await asyncio.create_subprocess_exec(
        *args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE
    )
    out, err = await process.communicate()
    if process.returncode != 0:
        return json.dumps({"error": err.decode("utf-8", "replace").strip()})
    return out.decode("utf-8", "replace")


@mcp.tool()
async def tool_diagnose_bsod() -> str:
    """Scans System logs for the last BSOD and returns [-5m, +1m] window as NDJSON."""
    script = str(PS_DIR / "diagnose-bsod.ps1")
    args = [POWERSHELL, "-NoProfile", "-File", script]
    process = await asyncio.create_subprocess_exec(
        *args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE
    )
    out, err = await process.communicate()
    if process.returncode != 0:
        return json.dumps({"error": err.decode("utf-8", "replace").strip()})
    return out.decode("utf-8", "replace")


if __name__ == "__main__":
    # Run the stdio server for MCP-native clients
    mcp.run()


