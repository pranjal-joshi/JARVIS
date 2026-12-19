"""ps_classify.ps1 must never rate a changing command look-only (it then runs without approval)."""
import base64
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

PWSH = shutil.which("pwsh") or next((str(p) for p in [Path.home() / ".local/bin/pwsh"] if p.exists()), None)
# the way the bridge runs it: -EncodedCommand, so execution policy for script files doesn't apply
SCRIPT = base64.b64encode(Path(__file__).with_name("ps_classify.ps1").read_text(encoding="utf-8").encode("utf-16-le")).decode()
pytestmark = pytest.mark.skipif(not PWSH, reason="no PowerShell")


def classify(cmd: str) -> dict:
    out = subprocess.run([PWSH, "-NoProfile", "-NonInteractive", "-EncodedCommand", SCRIPT], capture_output=True,
                         text=True, env={**os.environ, "JARVIS_PS_CMD": cmd}, timeout=60).stdout
    return json.loads(out.strip().splitlines()[-1])


@pytest.mark.parametrize("cmd", [
    "Get-ChildItem ~/x | ForEach-Object -MemberName Delete",
    "Get-Process Music | % Kill",
    '(Get-ChildItem ~/x).ForEach("Delete")',
    "(Get-Item a.txt).IsReadOnly = $true",
])
def test_changes_are_not_read(cmd):
    assert classify(cmd)["read"] is False


@pytest.mark.parametrize("cmd", [
    "Get-Process | ForEach-Object { $_.Name }",
    "Get-ChildItem | Where-Object { $_.Length -gt 1kb }",
    "(Get-Process).ForEach({ $_.Id })",
    "$n = (Get-Process).Count; $n",
])
def test_lookups_stay_read(cmd):
    assert classify(cmd)["read"] is True


@pytest.mark.parametrize("cmd", [
    "rm -rf ~", "cp a b", "mv a b", "find ~ -name x -delete", "find . -exec rm {} +", "bash -c ls",
    "osascript -e 'beep'", "security dump-keychain", "curl https://example.com", "python3 -c 1",
    "xargs rm", "sudo ls", "Remove-Item ~/x",
])
def test_mac_file_changes_and_shells_are_blocked(cmd):
    v = classify(cmd)
    assert v["read"] is False and v["block"]


@pytest.mark.parametrize("cmd", [
    "pmset sleepnow", "sysctl -w kern.x=1", "defaults write com.x y 1", "gh pr merge 3",
    "gh api repos/a/b -X DELETE", "kill 123", "top", "diskutil eraseDisk x", "Stop-Process -Name Music",
])
def test_mac_changes_ask(cmd):
    v = classify(cmd)
    assert v["read"] is False and not v["block"]


@pytest.mark.parametrize("cmd", [
    "df -h", "pmset -g batt", "sysctl -n hw.memsize", "sw_vers", "ps -Aceo pid,pcpu,comm -r",
    "gh pr list --json number", "defaults read com.apple.dock", "find ~ -name '*.pdf'", "top -l 1 -n 5",
    "Get-Uptime",
])
def test_mac_lookups_stay_read(cmd):
    assert classify(cmd)["read"] is True
