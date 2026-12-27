"""Bounded, local-only audio/PDF adapters for the Windows trial. No model download here."""
import array, base64, io, subprocess, tempfile, wave
from pathlib import Path
from prepare_speech import ROOT, MODEL, valid

FORMATS={"m4a":"mov","mp3":"mp3","wav":"wav","aif":"aiff","aiff":"aiff"}

def audio(data, ext, transcribe=False):
    if ext not in FORMATS:
        raise ValueError("请选择 M4A、MP3、WAV 或 AIFF。")
    with tempfile.TemporaryDirectory(prefix="EchoMind-") as folder:
        src=Path(folder)/("input."+ext)
        dst=Path(folder)/"sample.wav"
        src.write_bytes(data)
        try:
            subprocess.run(["ffmpeg","-nostdin","-v","error","-protocol_whitelist","file,pipe","-f",FORMATS[ext],
                            "-i",str(src),"-map","0:a:0","-vn","-t","181","-ac","1","-ar","16000",
                            "-c:a","pcm_s16le",str(dst)],capture_output=True,check=True,timeout=18)
            with wave.open(str(dst)) as stream:
                frames=stream.getnframes()
                samples=array.array('h',stream.readframes(frames))
        except (subprocess.SubprocessError,OSError,wave.Error,EOFError):
            raise ValueError("音频无法解码，请检查文件与本机 FFmpeg。") from None
        duration=frames/16000
        if not 1<=duration<=180: raise ValueError("请导入 1 秒至 3 分钟的英语片段。")
        if not transcribe:
            return {"duration":duration,"wave":base64.b64encode(dst.read_bytes()).decode()}
        if sum(abs(sample)>262 for sample in samples)<400:
            raise ValueError("没有检测到清晰声音，请更换文件或手动听写。")
        tool=ROOT/"build/asr-win/Release/whisper-cli.exe"
        model=ROOT/"Resources"/MODEL
        if not tool.is_file() or not valid(model):
            raise ValueError("本地转写组件未就绪，请先运行 python Tools/prepare_speech.py --windows。仍可手工补文。")
        try:
            p=subprocess.run([str(tool),"-m",str(model.relative_to(ROOT)),"-f",str(dst),"-t","4","-l","en","-np","-nt","-sns"],
                             cwd=ROOT,capture_output=True,check=True,timeout=130)
        except (subprocess.SubprocessError,OSError):
            raise ValueError("本次转写未完成。可以重试或手动补文。") from None
        text=" ".join(p.stdout.decode("utf-8","replace").split())
        if not any(c.isascii() and c.isalpha() for c in text) or len(text)>20000:
            raise ValueError("没有获取有效英文，请手动校对。")
        return {"text":text}

def pdf(data, first, last):
    try:
        from pypdf import PdfReader
        doc=PdfReader(io.BytesIO(data))
        if doc.is_encrypted: return {"error":"暂不支持加密的 PDF。"}
        total=len(doc.pages)
        if not total: return {"error":"PDF 没有可读页面。"}
        if first is None: return {"count":total}
        if not 1<=first<=last<=total or last-first>=12:
            return {"error":"请选择有效的连续页码，每次最多 12 页。"}
        pages=[doc.pages[i].extract_text() for i in range(first-1,last)]
        if sum(map(len,pages))>20000: return {"error":"正文过长，请缩小页码范围。"}
        return dict(action="joinPages",first=first,last=last,count=total,pages=pages)
    except Exception:
        return {"error":"无法读取 PDF，请检查文件及本机 pypdf 环境。"}

def process(command):
    data=base64.b64decode(command["raw"],validate=True)
    if not data or len(data)>20*1024*1024: return {"error":"请选择 20 MB 以内的文件。"}
    if command["action"]=="pdf":
        return pdf(data,command.get("first"),command.get("last"))
    return audio(data,command["kind"],command["action"]=="transcribe")
