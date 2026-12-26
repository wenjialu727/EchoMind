"""Test the same core on Linux. Only source folders are mounted read-only."""
from pathlib import Path
import subprocess, sys, shutil

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'build'
def main():
    OUTPUT.mkdir(exist_ok=True)
    if not shutil.which('docker'):
        sys.exit("Docker is required on Windows. On macOS use swift test.")
    cmd=['docker','run','--rm','--network','none','--pull=never','--tmpfs','/tmp:exec','-e','HOME=/tmp','-w','/work']
    for rel in ['Package.swift','Core','CoreTests','App','AppTests','UITests']:
        if (ROOT/rel).exists():
            cmd+=['--mount','type=bind,src='+str(ROOT/rel)+',dst=/work/'+rel+',readonly']
    cmd += ['swift:6.1.2-noble','bash','-ec',
        'swift --version; for dir in App AppTests UITests; do if test -d "$dir"; then swiftc -frontend -parse "$dir"/*.swift; fi; done; swift test -j 4 --scratch-path /tmp/out']
    proc=subprocess.run(cmd,cwd=ROOT,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=240)
    (OUTPUT/'linux.log').write_bytes(proc.stdout)
    sys.stdout.buffer.write(proc.stdout)
    return proc.returncode
if __name__ == '__main__':
    raise SystemExit(main())
