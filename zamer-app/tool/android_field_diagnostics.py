"""Preserve field-smoke evidence without downgrading an assertion or crash."""
from datetime import datetime, timezone
import json
from pathlib import Path
import subprocess
import time
import xml.etree.ElementTree as ET


class DeviceUnavailableError(RuntimeError):
    """The device transport has gone away; this is not a UI assertion."""


def probe_transport():
    """Only explicit offline/missing ADB observations are classified as lost."""
    try:
        result = subprocess.run(
            ["adb", "-s", "emulator-5554", "get-state"], timeout=5,
            capture_output=True, text=True, check=False,
        )
    except (OSError, subprocess.SubprocessError) as err:
        return "unknown", str(err)
    detail = (result.stdout + " " + result.stderr).strip()
    if result.returncode == 0 and result.stdout.strip() == "device":
        return "device", detail
    lower = detail.lower()
    if "offline" in lower or "not found" in lower or "no devices/emulators found" in lower:
        return "unavailable", detail
    return "unknown", detail


class FieldEvidence:
    def __init__(self, out, *, transport=probe_transport, sleep=time.sleep):
        self.out = Path(out)
        self.transport = transport
        self.sleep = sleep
        self.started = time.monotonic()

    def event(self, kind, name, status, **details):
        record = dict(
            at=datetime.now(timezone.utc).isoformat(),
            elapsed_s=round(time.monotonic() - self.started, 3),
            kind=kind, name=name, status=status, **details,
        )
        with (self.out / "checkpoints.jsonl").open("a", encoding="utf-8") as file:
            file.write(json.dumps(record, ensure_ascii=False) + "\n")

    def screen(self, name, markers, *, dump, capture):
        self.event("screen", name, "started", expected=list(markers))
        self.sleep(2)
        for _ in range(35 if name.startswith("elevation-") else 6):
            try:
                nodes, xml = dump()
            except (ET.ParseError, subprocess.SubprocessError) as err:
                print("Waiting for UI:", err, flush=True)
                state, detail = self.transport()
                self.event("screen", name, "retry", error=str(err),
                           transport=state, transport_detail=detail)
                if state == "unavailable":
                    # Confirm the loss rather than failing on one transient
                    # ADB reconnect while the emulator is still running.
                    self.sleep(1)
                    state, detail = self.transport()
                    self.event("screen", name, "transport-recheck",
                               transport=state, transport_detail=detail)
                    if state == "unavailable":
                        self.event("screen", name, "device-unavailable", detail=detail)
                        raise DeviceUnavailableError(
                            f"Android transport unavailable while verifying {name}: {detail}"
                        ) from err
                continue
            (self.out / (name + "-latest.xml")).write_bytes(xml)
            if any(m in label for m in markers for label, _ in nodes):
                # Keep the actual matched hierarchy even if the device dies
                # between observing the marker and taking the screenshot.
                (self.out / (name + ".xml")).write_bytes(xml)
                self.event("screen", name, "marker-matched")
                try:
                    capture(name)
                except (OSError, subprocess.SubprocessError) as err:
                    self.event("screen", name, "capture-failed", error=str(err))
                    raise
                self.event("screen", name, "verified")
                print(name, "verified", [n[0][:44] for n in nodes[:14]], flush=True)
                return nodes
            self.sleep(1)
        # A failed screenshot must not replace the original UI assertion.
        try:
            capture(name + "-unconfirmed")
        except (OSError, subprocess.SubprocessError) as err:
            self.event("screen", name, "capture-failed", error=str(err))
        self.event("screen", name, "unconfirmed", expected=list(markers))
        raise AssertionError("Could not verify " + name)

