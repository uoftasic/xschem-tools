"""klayout-tools' own listener (klayout_tools.schematic.listener.Server) with a stand-in handler, for
tests/test_contract.sh. Logs every line it receives and every reply it sends as JSON lines to <log>; prints its
port, then serves until <seconds> pass.

    python3 kt_listener.py <klayout-tools python folder> <log> <seconds>
"""
import json
import sys
import time

sys.path.insert(0, sys.argv[1])
from klayout_tools.schematic import listener  # noqa: E402

log = open(sys.argv[2], "w", buffering=1)


class Handler:
    def select_instances(self, schematic, instances):
        if schematic.endswith("long.sch"):
            # an error message far over the contract's 4096 characters: the listener must cut it (SCH-9)
            raise listener.ProbeError("failed", "x" * 20000)
        if schematic.endswith("unlinked.sch"):
            raise listener.ProbeError("not_linked", "no layout is linked to " + schematic)
        found = [i for i in instances if not i.startswith("missing")]
        return {"found": found, "missing": [i for i in instances if i not in found],
                "layout": {"file": "/tmp/top.gds", "cell": "top"}}

    def push_to_layout(self, schematic):
        return {"layout": {"file": "/tmp/top.gds", "cell": "top"}}


real_reply = listener.reply


def logged(line, handler):
    out = real_reply(line, handler)
    log.write(json.dumps({"got": line.decode("utf-8", "replace"), "sent": out}) + "\n")
    return out


listener.reply = logged
server = listener.Server(Handler(), 0)
print(server.port, flush=True)
end = time.monotonic() + float(sys.argv[3])
while time.monotonic() < end:
    server.poll()
    time.sleep(0.01)
