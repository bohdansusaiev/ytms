#!/usr/bin/env python3
"""How long the running ytms-dev is stuck each time a page opens: PERFORMANCE.md says how to compare two builds.

    ./scripts/measure-pages.py liked allSongs      # pages as the dev harness's `ui` names them; two or more

It switches between the pages and asks the main thread for an answer every 8 ms. Medians, per page:
blocked   how long the answers kept it waiting, in all
longest   the longest single wait
settled   when the last one ended, a list that loads again included
"""
import http.client
import json
import statistics
import sys
import time

ROUNDS, WATCH, SLOW = 8, 2.0, 0.012   # seconds after a switch; how much over the usual answer counts as a wait


def call(tool, **arguments):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                       "params": {"name": tool, "arguments": arguments}})
    connection = http.client.HTTPConnection("127.0.0.1", 47811, timeout=30)
    connection.request("POST", "/mcp", body, {"Content-Type": "application/json",
                                              "Accept": "application/json, text/event-stream"})
    return json.loads(connection.getresponse().read())["result"]["content"][0]["text"]


def answer():
    start = time.time()
    call("ui")
    return time.time() - start


pages = sys.argv[1:]
if len(pages) < 2:
    sys.exit(__doc__)
account = json.loads(call("app_state"))["account"]
if not account["signedIn"] or account["liked"] is None:
    sys.exit("Not signed in or still loading, so its pages are empty. Is macOS asking for the Keychain password?")
for page in pages * 2:   # once from the disk, once warm
    call("ui", page=page)
    time.sleep(3)
usual = statistics.median(answer() for _ in range(100))
waits = {page: [] for page in pages}
for page in pages * ROUNDS:
    start = time.time()
    blocked = longest = settled = 0
    call("ui", page=page)
    wait = time.time() - start - usual
    while True:
        if wait > SLOW:
            blocked, longest, settled = blocked + wait, max(longest, wait), time.time() - start
        if time.time() - start > WATCH:
            break
        time.sleep(0.008)
        wait = answer() - usual
    waits[page].append((blocked, longest, settled))
for page, rounds in waits.items():
    blocked, longest, settled = (round(1000 * statistics.median(column)) for column in zip(*rounds))
    print(f"{page:12} blocked {blocked:4} ms   longest {longest:4} ms   settled {settled:4} ms")
