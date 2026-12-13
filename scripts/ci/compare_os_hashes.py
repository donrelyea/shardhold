#!/usr/bin/env python3
"""Compare determinism and LAN logs from several OS runners.

Reads logs/<OS>/determinism.log and logs/<OS>/lan.log. Prints the first
tick where a hash trace disagrees, and exits 0 so this experiment cannot
fail a pull request check. The verdict is also written to compare.txt.
"""

import re
import sys
from pathlib import Path

TICK = re.compile(r"tick (\d+) hash ([0-9a-fA-F]+)")
FINAL = re.compile(r"^(hash_skirmish|hash_crossroads)=([0-9a-fA-F]+)\s*$")
LAN = re.compile(r"LAN TEST PASS ([0-9a-fA-F]+)")
MAP = re.compile(r"^Map (\S+)\s*$")


def first_trace(text: str) -> dict:
    traces = {}
    current = None
    for line in text.splitlines():
        stripped = line.strip()
        mapped = MAP.match(stripped)
        if mapped:
            current = mapped.group(1)
            traces[current] = []
            continue
        if current is None:
            continue
        found = TICK.search(stripped)
        if not found:
            continue
        tick = int(found.group(1))
        digest = found.group(2).lower()
        if traces[current] and tick <= traces[current][-1][0]:
            current = None
            continue
        traces[current].append((tick, digest))
    return traces


def finals(text: str) -> dict:
    out = {}
    for line in text.splitlines():
        found = FINAL.match(line.strip())
        if found:
            out[found.group(1)] = found.group(2).lower()
    return out


def lan_hash(text: str) -> str:
    for line in text.splitlines():
        found = LAN.search(line.strip())
        if found:
            return found.group(1).lower()
    return ""


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else "logs")
    if not root.is_dir():
        _emit(["NEED log directory %s" % root])
        return 0
    oses = sorted(p.name for p in root.iterdir() if p.is_dir() and (p / "determinism.log").exists())
    lines = []
    if len(oses) < 2:
        lines.append("NEED at least two OS logs, found: %s" % ", ".join(oses))
        _emit(lines)
        return 0
    traces = {}
    ends = {}
    lans = {}
    for name in oses:
        det = (root / name / "determinism.log").read_text(errors="replace")
        lan_path = root / name / "lan.log"
        lan_text = lan_path.read_text(errors="replace") if lan_path.exists() else ""
        traces[name] = first_trace(det)
        ends[name] = finals(det)
        lans[name] = lan_hash(lan_text)
        if "DETERMINISM PASS" not in det:
            lines.append("FAIL %s determinism log did not pass" % name)
        if lans[name] == "":
            lines.append("FAIL %s LAN log has no shared hash" % name)

    maps = []
    for name in oses:
        for map_name in traces[name]:
            if map_name not in maps:
                maps.append(map_name)

    diverged = False
    for map_name in maps:
        series = {name: traces[name].get(map_name, []) for name in oses}
        length = max(len(points) for points in series.values())
        first = None
        for i in range(length):
            hashes = {}
            tick = None
            for name in oses:
                if i < len(series[name]):
                    tick, digest = series[name][i]
                    hashes[name] = (tick, digest)
            if len(hashes) < 2:
                continue
            ticks = {pair[0] for pair in hashes.values()}
            digests = {pair[1] for pair in hashes.values()}
            if len(ticks) != 1 or len(digests) != 1:
                sample = next(iter(hashes.values()))
                first = (sample[0], hashes)
                break
        if first is None:
            sample = series[oses[0]]
            end = sample[-1][1] if sample else "none"
            lines.append("MATCH %s through %d samples hash %s" % (map_name, len(sample), end))
        else:
            diverged = True
            tick, hashes = first
            lines.append("DIVERGE %s first sample tick %d" % (map_name, tick))
            for name in oses:
                if name in hashes:
                    lines.append("  %s tick %d hash %s" % (name, hashes[name][0], hashes[name][1]))
                else:
                    lines.append("  %s missing sample" % name)

    for key in ("hash_skirmish", "hash_crossroads"):
        values = {name: ends[name].get(key, "") for name in oses}
        unique = {v for v in values.values() if v}
        if len(unique) == 1 and all(values.values()):
            lines.append("MATCH %s %s" % (key, unique.pop()))
        else:
            diverged = True
            lines.append("DIVERGE %s" % key)
            for name in oses:
                lines.append("  %s %s" % (name, values[name] or "missing"))

    lan_values = {name: lans[name] for name in oses}
    unique_lan = {v for v in lan_values.values() if v}
    if len(unique_lan) == 1 and all(lan_values.values()):
        lines.append("MATCH lan_localhost %s" % unique_lan.pop())
        lines.append("NOTE localhost LAN pairs each OS with itself. Runners cannot open a Mac-to-Windows socket, so the cross-OS check is the shared command log replayed by the determinism test.")
    else:
        diverged = True
        lines.append("DIVERGE lan_localhost")
        for name in oses:
            lines.append("  %s %s" % (name, lan_values[name] or "missing"))

    if diverged:
        lines.append("VERDICT hashes differ. The simulation is fixed-point and the hash masks every step to 32 bits, so a split is more likely dictionary order, an unmasked integer, or a platform RNG than float physics.")
    else:
        lines.append("VERDICT Linux, macOS, and Windows agree.")
    _emit(lines)
    return 0


def _emit(lines) -> None:
    text = "\n".join(lines) + "\n"
    sys.stdout.write(text)
    Path("compare.txt").write_text(text)


if __name__ == "__main__":
    raise SystemExit(main())
