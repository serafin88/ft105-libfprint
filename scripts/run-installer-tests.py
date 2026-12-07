#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
"""Run the existing FT105 installer regression suites, not the installer.

Default: eight unprivileged mock/fixture suites. Ownership suites are
separate and require an explicitly selected, disposable test environment.
Never run the interactive PAM test or a production management operation.
"""

import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time

PROJECT = Path(__file__).resolve().parent.parent
SUITES = (
    ("conflicts", 25, False),
    ("manifest", 30, True),
    ("purge-failure", 3, False),
    ("purge-integration", 9, False),
    ("purge-offline", 12, False),
    ("purge-storage", 17, False),
    ("purge", 17, True),
    ("transactions", 11, False),
    ("uninstall", 18, False),
    ("update", 15, False),
)
TIMEOUT = 180


def utc_now():
    return dt.datetime.now(dt.timezone.utc).isoformat()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def script_path(name):
    return PROJECT / "scripts" / f"test-installer-{name}.sh"


def parse_summary(output):
    marker = "===== SUMMARY ====="
    if marker not in output:
        return None
    summary = output.rsplit(marker, 1)[1]
    match = re.fullmatch(
        r"\s*PASS: (\d+)/(\d+)\s+FAIL: (\d+)/(\d+)\s*", summary
    )
    if not match:
        return None
    passed, total, failed, fail_total = map(int, match.groups())
    if total != fail_total or passed + failed != total:
        return None
    return {"passed": passed, "failed": failed, "total": total}


def stop_group(process):
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    process.wait()


def run_suite(name, expected, report_dir, env):
    path = script_path(name)
    log = report_dir / f"{name}.log"
    entry = {"name": name, "expected": expected, "log": log.name}
    start = time.monotonic()
    timed_out = False
    interrupted = False
    launch_error = None
    rc = None
    with log.open("wb") as out:
        try:
            process = subprocess.Popen(
                ["/bin/bash", str(path)], cwd=PROJECT, env=env,
                stdin=subprocess.DEVNULL, stdout=out,
                stderr=subprocess.STDOUT, start_new_session=True,
            )
        except OSError as exc:
            launch_error = str(exc)
        else:
            try:
                rc = process.wait(timeout=TIMEOUT)
            except subprocess.TimeoutExpired:
                timed_out = True
                stop_group(process)
                rc = process.returncode
            except KeyboardInterrupt:
                interrupted = True
                stop_group(process)
                rc = process.returncode
    summary = parse_summary(log.read_text(encoding="utf-8", errors="replace"))
    entry.update(exit_code=rc, duration_seconds=round(time.monotonic()-start, 3),
                 summary=summary)
    if interrupted:
        entry.update(status="FAIL", reason="interrupted")
    elif timed_out:
        entry.update(status="FAIL", reason="timeout")
    elif launch_error:
        entry.update(status="FAIL", reason="launch_error", detail=launch_error)
    elif rc != 0:
        entry.update(status="FAIL", reason="nonzero_exit")
    elif summary != {"passed": expected, "failed": 0, "total": expected}:
        entry.update(status="FAIL", reason="missing_or_unexpected_summary")
    else:
        entry.update(status="PASS")
    return entry, interrupted


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ownership-only", action="store_true",
                        help="run the two root-only fixture suites instead")
    parser.add_argument("--isolated-test-system", action="store_true",
                        help="confirm a disposable isolated test environment; required with --ownership-only")
    args = parser.parse_args()
    if args.ownership_only:
        if os.geteuid() != 0 or not args.isolated_test_system:
            parser.error("ownership suites require UID 0 in an explicitly confirmed isolated test system")
        # These fixtures require an actual change to UID/GID 65534.
        # A single-ID rootless user namespace cannot satisfy this condition.
        try:
            with tempfile.TemporaryDirectory(prefix="ft105-owner-check-") as temp:
                probe = Path(temp) / "fixture"
                probe.touch()
                os.chown(probe, 65534, 65534)
                if (probe.stat().st_uid, probe.stat().st_gid) != (65534, 65534):
                    raise OSError("ownership change not effective")
        except OSError as exc:
            parser.error(f"ownership fixture unavailable: {exc}")
    elif os.geteuid() == 0 or args.isolated_test_system:
        parser.error("default suite must run as an ordinary user without ownership options")

    os.umask(0o077)
    sources = [PROJECT / "scripts" / "install-ft105.sh", Path(__file__).resolve()]
    sources.extend(script_path(name) for name, _, _ in SUITES)
    for path in sources:
        if not path.is_file() or path.is_symlink():
            parser.error(f"missing or unexpected source: {path.name}")
    source_hashes = {str(p.relative_to(PROJECT)): digest(p) for p in sources}
    build = PROJECT / "build"
    build.mkdir(exist_ok=True)
    report_dir = Path(tempfile.mkdtemp(prefix="installer-tests.", dir=build))
    env = {"PATH": "/usr/bin:/bin", "LC_ALL": "C", "LANG": "C",
           "HOME": str(report_dir)}
    # Do not inherit shell startup hooks, library overrides or exported functions.
    report = {"schema_version": 1, "started_utc": utc_now(),
              "scope": "ownership-only" if args.ownership_only else "unprivileged",
              "source_sha256": source_hashes, "suites": []}
    cancelled = False
    print("===== FT105 INSTALLER REGRESSION TESTS =====", flush=True)
    print("Scope:", report["scope"], flush=True)
    for name, expected, needs_root in SUITES:
        if needs_root != args.ownership_only or cancelled:
            entry = {"name": name, "expected": expected, "status": "SKIP",
                     "reason": "interrupted" if cancelled else "outside_selected_scope"}
        else:
            entry, cancelled = run_suite(name, expected, report_dir, env)
        report["suites"].append(entry)
        result = entry.get("summary")
        count = f" ({result['passed']}/{result['total']})" if result else ""
        reason = f" [{entry['reason']}]" if "reason" in entry else ""
        print(f"{name}: {entry['status']}{count}{reason}", flush=True)
    unchanged = all(digest(p) == source_hashes[str(p.relative_to(PROJECT))] for p in sources)
    selected = [s for s in report["suites"] if s["status"] != "SKIP"]
    passed = sum(s["status"] == "PASS" for s in selected)
    expected_selected = sum(expected for _, expected, root in SUITES if root == args.ownership_only)
    report.update(finished_utc=utc_now(), source_unchanged=unchanged,
                  selected_expected_cases=expected_selected,
                  passed_suites=passed, failed_suites=len(selected)-passed,
                  skipped_suites=len(SUITES)-len(selected),
                  complete_inventory_run=False)
    expected_suites = sum(root == args.ownership_only for _, _, root in SUITES)
    ok = unchanged and not cancelled and passed == expected_suites and len(selected) == expected_suites
    report["selected_scope_status"] = "PASS" if ok else "FAIL"
    (report_dir / "report.json").write_text(json.dumps(report, indent=2)+"\n", encoding="utf-8")
    print(f"\nSelected suites: {passed}/{expected_suites} PASS")
    print(f"Selected expected cases: {expected_selected}")
    print(f"Skipped suites: {report['skipped_suites']}")
    print(f"Source files unchanged: {'YES' if unchanged else 'NO'}")
    print(f"Report: {report_dir.relative_to(PROJECT)}/report.json")
    print(f"Selected scope: {report['selected_scope_status']}")
    return 130 if cancelled else (0 if ok else 1)


if __name__ == "__main__":
    sys.exit(main())
