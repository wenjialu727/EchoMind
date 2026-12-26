"""Test the same core on Linux. Only source folders are mounted read-only."""
from pathlib import Path
import subprocess, sys, shutil, json

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'build'
def main():
    OUTPUT.mkdir(exist_ok=True)
    if not shutil.which('docker'):
        sys.exit("Docker is required on Windows. On macOS use swift test.")
    cmd=['docker','run','--rm','--network','none','--pull=never','--tmpfs','/tmp:exec','-e','HOME=/tmp','-w','/work']
    for rel in ['Package.swift','Core','CoreTests','App','AppTests','UITests','Tools/Probe','Resources/Starter.json']:
        if (ROOT/rel).exists():
            cmd+=['--mount','type=bind,src='+str(ROOT/rel)+',dst=/work/'+rel+',readonly']
    cmd += ['swift:6.1.2-noble','bash','-ec',
        'swift --version; for dir in App AppTests UITests; do if test -d "$dir"; then swiftc -frontend -parse "$dir"/*.swift; fi; done; '
        'swift test -j 4 --scratch-path /tmp/out; '
        'swiftc Core/*.swift Tools/Probe/main.swift -o /tmp/probe; '
        'echo ===READER===; /tmp/probe Resources/Starter.json']
    proc=subprocess.run(cmd,cwd=ROOT,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=240)
    log,_,body=proc.stdout.partition(b'===READER===\n')
    (OUTPUT/'linux.log').write_bytes(log)
    sys.stdout.buffer.write(log)
    if not proc.returncode:
        data=json.loads(body)
        assert [x['senseID'] for x in data['items']]==['bank.shore','bank.finance','take-off.flight','take-off.remove']
        assert all(len(x['alternatives'])==1 for x in data['items'])
        template=(ROOT/'Tools/review.html').read_text(encoding='utf8')
        html=template.replace('__SNAPSHOT__', json.dumps(data,ensure_ascii=False).replace('<',r'\u003c'))
        (OUTPUT/'reader.html').write_text(html,encoding='utf8')
        (OUTPUT/'snapshot.json').write_bytes(body)
        print("Verified four source anchors. Open build/reader.html.")
    return proc.returncode
if __name__ == '__main__':
    raise SystemExit(main())
