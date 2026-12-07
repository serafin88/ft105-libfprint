#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
"""Validate and combine the two FT105 installer fixture reports."""
import argparse
import datetime as dt
import hashlib
import json
from pathlib import Path
import re
import sys
import tempfile

PROJECT = Path(__file__).resolve().parent.parent
SUITES = {
    'conflicts': (25, 'unprivileged'),
    'manifest': (30, 'ownership-only'),
    'purge-failure': (3, 'unprivileged'),
    'purge-integration': (9, 'unprivileged'),
    'purge-offline': (12, 'unprivileged'),
    'purge-storage': (17, 'unprivileged'),
    'purge': (17, 'ownership-only'),
    'transactions': (11, 'unprivileged'),
    'uninstall': (18, 'unprivileged'),
    'update': (15, 'unprivileged'),
}
SOURCES = {'scripts/install-ft105.sh', 'scripts/run-installer-tests.py'} | {
    f'scripts/test-installer-{name}.sh' for name in SUITES
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    require(path.is_file() and not path.is_symlink(), f'Unexpected file: {path.name}')
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate(path, scope, current):
    report_hash = digest(path)
    report = json.loads(path.read_text(encoding='utf-8'))
    require(report['schema_version'] == 1, 'Unsupported input schema')
    require(report['scope'] == scope, f'Expected scope {scope}')
    require(report['source_sha256'] == current, f'Source mismatch in {scope}')
    require(report['source_unchanged'] is True, f'Source changed in {scope}')
    require(report['selected_scope_status'] == 'PASS', f'Failed scope: {scope}')
    entries = report['suites']
    require(len(entries) == len(SUITES), 'Unexpected suite count')
    require({e['name'] for e in entries} == set(SUITES), 'Unexpected suite inventory')
    selected = {}
    for e in entries:
        name = e['name']
        expected, owner = SUITES[name]
        require(e['expected'] == expected, f'Unexpected count: {name}')
        if owner != scope:
            require(e['status'] == 'SKIP' and e.get('reason') == 'outside_selected_scope',
                    f'Unexpected out-of-scope result: {name}')
            continue
        require(e['status'] == 'PASS' and e['exit_code'] == 0, f'Suite failed: {name}')
        require(e['summary'] == {'passed': expected, 'failed': 0, 'total': expected},
                f'Invalid summary: {name}')
        require(e['log'] == name + '.log', f'Unexpected log name: {name}')
        log = path.parent / e['log']
        log_hash = digest(log)
        content = log.read_text(encoding='utf-8', errors='replace')
        marker = '===== SUMMARY ====='
        require(marker in content, f'Missing log summary: {name}')
        match = re.fullmatch(r'\s*PASS: (\d+)/(\d+)\s+FAIL: (\d+)/(\d+)\s*',
                             content.rsplit(marker, 1)[1])
        require(match is not None and tuple(map(int, match.groups())) ==
                (expected, expected, 0, expected), f'Log summary mismatch: {name}')
        require(digest(log) == log_hash, f'Log changed during review: {name}')
        duration = e['duration_seconds']
        require(isinstance(duration, (int, float)) and 0 <= duration < float('inf'),
                f'Invalid duration: {name}')
        selected[name] = {'name': name, 'scope': scope, 'status': 'PASS',
                          'passed': expected, 'failed': 0, 'total': expected,
                          'duration_seconds': duration, 'log_sha256': log_hash}
    total = sum(e['total'] for e in selected.values())
    require(report['selected_expected_cases'] == total, 'Scope case count mismatch')
    require(report['passed_suites'] == len(selected) and report['failed_suites'] == 0
            and report['skipped_suites'] == len(SUITES) - len(selected),
            'Scope suite count mismatch')
    require(digest(path) == report_hash, 'Input report changed during review')
    return selected, {'scope': scope, 'report_sha256': report_hash,
                      'started_utc': report['started_utc'],
                      'finished_utc': report['finished_utc'], 'cases': total}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('unprivileged_report', type=Path)
    p.add_argument('ownership_report', type=Path)
    args = p.parse_args()
    try:
        current = {name: digest(PROJECT / name) for name in sorted(SOURCES)}
        a, meta_a = validate(args.unprivileged_report, 'unprivileged', current)
        b, meta_b = validate(args.ownership_report, 'ownership-only', current)
        require(not (a.keys() & b.keys()), 'Duplicate selected suites')
        combined = a | b
        require(set(combined) == set(SUITES), 'Incomplete inventory')
        require(all(digest(PROJECT / n) == h for n, h in current.items()),
                'Source changed during merge')
        total = sum(e['total'] for e in combined.values())
        report = {'schema_version': 1, 'report_type': 'combined-installer-fixtures',
                  'created_utc': dt.datetime.now(dt.timezone.utc).isoformat(),
                  'status': 'PASS', 'source_sha256': current,
                  'input_runs': [meta_a, meta_b],
                  'suites': [combined[n] for n in SUITES],
                  'passed_suites': len(combined), 'failed_suites': 0,
                  'passed_cases': total, 'failed_cases': 0, 'total_cases': total,
                  'limitations': ['Mock and filesystem fixture tests only.',
                                  'No production installation, biometric hardware or release binary validation.',
                                  'Ownership isolation is an operator procedure, not attested by input JSON.',
                                  'Hashes identify input files but are not digital signatures.']}
        build = PROJECT / 'build'
        build.mkdir(exist_ok=True)
        out = Path(tempfile.mkdtemp(prefix='installer-combined.', dir=build)) / 'report.json'
        with out.open('x', encoding='utf-8') as f:
            json.dump(report, f, indent=2, allow_nan=False)
            f.write('\n')
        print('===== FT105 COMBINED INSTALLER TEST REPORT =====')
        print(f'PASS: Identical source inventory ({len(current)} files)')
        print('PASS: Both input reports and all selected log summaries')
        print(f'Suites: {len(combined)}/{len(SUITES)} PASS')
        print(f'Cases: {total}/{total} PASS')
        print('Scope: installer fixtures only')
        print('Report:', out.relative_to(PROJECT))
        print('SHA256:', digest(out))
        return 0
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print(f'ERROR: {exc}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
