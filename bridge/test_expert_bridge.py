"""Process-tree cleanup for expert bridge jobs."""

import os
import subprocess
import sys
import time

import pytest

import expert_bridge as b


def _alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    # A process group kill can briefly leave a zombie until launchd/init reaps it.
    stat = subprocess.run(["ps", "-p", str(pid), "-o", "stat="], capture_output=True, text=True).stdout.strip()
    return bool(stat) and not stat.startswith("Z")


@pytest.mark.skipif(os.name != "posix", reason="POSIX process groups")
def test_kill_tree_stops_parent_and_child(tmp_path):
    marker = tmp_path / "child.pid"
    parent_code = (
        "import subprocess, sys, time\n"
        "child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)'])\n"
        "open(sys.argv[1], 'w').write(str(child.pid))\n"
        "time.sleep(60)\n"
    )
    p = b._popen([sys.executable, "-c", parent_code, str(marker)], stdin=subprocess.DEVNULL,
                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    child_pid = None
    try:
        assert os.getpgid(p.pid) == p.pid
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and (not marker.exists() or not marker.read_text().strip()):
            time.sleep(0.05)
        child_pid = int(marker.read_text().strip())
        assert _alive(child_pid)
        b._kill_tree(p)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and (_alive(p.pid) or _alive(child_pid)):
            time.sleep(0.05)
        assert not _alive(p.pid)
        assert not _alive(child_pid)
    finally:
        if p.poll() is None:
            p.kill()
        if child_pid and _alive(child_pid):
            try:
                os.kill(child_pid, 9)
            except ProcessLookupError:
                pass
