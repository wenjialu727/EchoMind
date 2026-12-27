"""Fetch the pinned CPU recognizer and English weights. No credentials or audio are sent."""
from pathlib import Path
import argparse, hashlib, plistlib, shutil, subprocess, zipfile, tempfile
ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / 'build'
MODEL = 'ggml-tiny.en-q5_1.bin'
RELEASE = 'https://github.com/ggml-org/whisper.cpp/releases/download/v1.9.2/'
MAC = 'whisper-v1.9.2-xcframework.zip'
WIN = 'whisper-bin-x64.zip'
SHA = {MODEL:'c77c5766f1cef09b6b7d47f21b546cbddd4157886b3b5d6d4f709e91e66c7c2b',
       MAC:'af74fed13ea7f2d5ca2a39d9f58ec177713fafd7cab63aef4e27b79f3ceca80b',
       WIN:'49dcc16de826f20bd53d44f947a1ae49dfa81f86cad67a64d80820cb192d674a'}
def valid(path):
    return path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == SHA[path.name]

def prepare(path, urls):
    if not valid(path):
        with tempfile.TemporaryDirectory(dir=BUILD) as temp:
            part=Path(temp)/path.name
            for url in urls:
                code=subprocess.run(['curl','-q','-fsSL','--connect-timeout','20','--max-time','160',
                                     '--retry','2','--retry-all-errors',url,'-o',str(part)]).returncode
                if not code and valid(part):
                    part.replace(path)
                    break
            else:
                raise RuntimeError('Download or checksum failed for '+path.name)
    print('Verified',path.name,SHA[path.name])

def main(windows):
    BUILD.mkdir(exist_ok=True)
    prepare(ROOT/'Resources'/MODEL,[
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/'+ref+'/'+MODEL+'?download=true'
        for ref in ['5359861c739e955e79d9a303bcbc70fb988958b1','main']])
    name=WIN if windows else MAC
    prepare(BUILD/name,[RELEASE+name])
    with zipfile.ZipFile(BUILD/name) as archive:
        if windows:
            archive.extractall(BUILD/'asr-win')
            return
        target=ROOT/'Vendor'/'whisper.xcframework'
        target.mkdir(parents=True,exist_ok=True)
        prefix='build-apple/whisper.xcframework/'
        info=plistlib.loads(archive.read(prefix+'Info.plist'))
        ios=[lib for lib in info['AvailableLibraries'] if lib['SupportedPlatform']=='ios']
        if len(ios)!=2:
            raise RuntimeError('Missing device or simulator library')
        info['AvailableLibraries']=ios
        (target/'Info.plist').write_bytes(plistlib.dumps(info))
        for member in archive.namelist():
            if member.endswith('/') or not any(member.startswith(prefix+lib['LibraryIdentifier']+'/') for lib in ios):
                continue
            out=target/member[len(prefix):]
            if target.resolve() not in out.resolve().parents:
                raise ValueError('Unexpected archive path')
            out.parent.mkdir(parents=True,exist_ok=True)
            with archive.open(member) as source, out.open('wb') as dest:
                shutil.copyfileobj(source,dest)
            if out.name=='whisper': out.chmod(0o755)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--windows',action='store_true')
    main(parser.parse_args().windows)
