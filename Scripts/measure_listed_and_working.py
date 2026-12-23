#!/usr/bin/env python3
import json
import os
import subprocess
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
cli = str(Path.home() / ".local/bin/claude")
helper = subprocess.Popen(
    ["node", str(root / "Helper/src/main.mjs")],
    cwd=root / "Helper",
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    text=True,
)
helper.stdout.readline()

def request(payload):
    helper.stdin.write(json.dumps(payload) + "\n")
    helper.stdin.flush()
    while True:
        line = helper.stdout.readline()
        message = json.loads(line)
        if message.get("id") == payload["id"]:
            return message

listed = request({"id": "list", "type": "listSessions", "limit": 20, "offset": 0})
listed_count = len(listed.get("sessions") or [])

cwd = str(root / "Fixtures/SliceProject")
keys = []
for index in range(5):
    key = f"work-{index}"
    keys.append(key)
    request({
        "id": key,
        "type": "start",
        "sessionKey": key,
        "cwd": cwd,
        "prompt": "Write a 200-word paragraph about mountains. Do not use tools.",
        "model": "haiku",
        "effort": "low",
        "cliPath": cli,
    })

time.sleep(6)
# Measure helper + descendant claude processes
ps = subprocess.check_output(["ps", "-ax", "-o", "pid=,rss=,pcpu=,command="], text=True)
rss = 0
cpu = 0.0
matched = 0
for line in ps.splitlines():
    if "claude" in line or "xcombiner" in line.lower() or "Helper/src/main.mjs" in line or "main.mjs" in line:
        parts = line.split(None, 3)
        if len(parts) < 4:
            continue
        rss += int(parts[1])
        cpu += float(parts[2])
        matched += 1

for key in keys:
    helper.stdin.write(json.dumps({"type": "close", "sessionKey": key}) + "\n")
helper.stdin.flush()
time.sleep(1)
helper.kill()

print(json.dumps({
    "listedCount": listed_count,
    "workingStarted": 5,
    "matchedProcesses": matched,
    "rssMb": round(rss / 1024, 1),
    "cpuPercent": round(cpu, 1),
}, indent=2))
