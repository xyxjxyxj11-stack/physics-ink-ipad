"""Compare 7 complete Core Text samples and 7 PNGs in alternating fresh processes.

Run on a quiet Mac with Xcode. Measures the sample preparation stage only.
Each pair uses the same text, the same seven faces, and the same pixel sizes.
No iPad timings or on-screen latency are inferred.
"""
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ENV = dict(os.environ, LC_ALL='C')


def probe(binary, name):
    out = subprocess.run(['/usr/bin/time', '-l', binary, '--'+name],
                         cwd=ROOT, env=ENV, capture_output=True, text=True, check=True)
    timing = re.search(r'Seven samples (?:rendered|decoded) ([0-9.]+) ms', out.stdout)
    memory = re.search(r'(\d+)\s+peak memory footprint', out.stderr)
    if not (timing and memory):
        raise RuntimeError(out.stdout + out.stderr)
    return {'ms': float(timing[1]), 'peakMiB': round(int(memory[1]) / 2**20, 3)}


if __name__ == '__main__':
    data = {'live': [], 'measure': []}
    with tempfile.TemporaryDirectory(prefix='physics-type-') as folder:
        exe = Path(folder) / 'samples'
        subprocess.run(['xcrun', 'swiftc', '-O', 'tools/han-previews.swift', '-o', exe],
                       cwd=ROOT, env=ENV, check=True)
        for step in range(6):
            order = list(data)[::1 if step % 2 == 0 else -1]
            for key in order:
                data[key].append(probe(exe, key))
    results = {mode: {key: round(statistics.median(row[key] for row in trials), 3)
                      for key in trials[0]} for mode, trials in data.items()}
    print(json.dumps({'trials': data, 'median': results}, indent=2))
