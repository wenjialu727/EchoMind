"""Windows media checks with the synthetic speech produced by desktop_probes.ps1."""
import array, io, random, re, subprocess, wave, json
from pathlib import Path
from pypdf import PdfWriter
from pypdf.generic import NameObject, DictionaryObject, DecodedStreamObject
from trial_media import pdf, audio, ROOT

def pages(lines, locked=False):
    doc=PdfWriter()
    for line in lines:
        page=doc.add_blank_page(width=590,height=340)
        font=DictionaryObject({NameObject("/Type"):NameObject("/Font"),NameObject("/Subtype"):NameObject("/Type1"),
                               NameObject("/BaseFont"):NameObject("/Helvetica")})
        page[NameObject("/Resources")]=DictionaryObject({NameObject("/Font"):DictionaryObject({NameObject("/F1"):doc._add_object(font)})})
        stream=DecodedStreamObject()
        stream.set_data(("BT /F1 18 Tf 40 220 Td ("+line+") Tj ET").encode("ascii"))
        page[NameObject("/Contents")]=doc._add_object(stream)
    if locked: doc.encrypt("demo")
    out=io.BytesIO()
    doc.write(out)
    return out.getvalue()

def main():
    folder=ROOT/"build/probes"
    folder.mkdir(exist_ok=True,parents=True)
    lines=["A lecture on river banks.","The river moves slowly."]
    sample=pages(lines)
    (folder/'lecture.pdf').write_bytes(sample)
    (folder/'blank.pdf').write_bytes(pages([lines[0],""]))
    assert pdf(sample,1,2)['pages']==lines and pdf(sample,2,2)['pages']==lines[1:]
    for item in [pdf(sample,2,1),pdf(sample,1,3),pdf(pages(lines,True),1,1),pdf(b'broken',1,1)]:
        assert "error" in item
    flight=folder/"flight.wav"
    assert flight.exists(),"Run Tools/desktop_probes.ps1 first"
    text=audio(flight.read_bytes(),"wav",True)["text"]
    reference=(ROOT/"Tools/narration.txt").read_text(encoding="utf8")
    words=lambda s:re.findall(r"[a-z]+",s.lower())
    assert text.lower().count("bank")>=2 and "take off" in text.lower()
    clips={}
    for ext in ["wav","mp3","m4a","aiff"]:
        file=folder/("flight."+ext)
        if ext!="wav":
            subprocess.run(["ffmpeg","-nostdin","-v","error","-y","-i",str(flight),str(file)],check=True)
        clips[ext]=audio(file.read_bytes(),ext)["duration"]
    assert max(clips.values())-min(clips.values())<0.25
    for duration in (0.4,3,181):
        f=folder/("quiet-"+str(duration)+".wav")
        with wave.open(str(f),"wb") as stream:
            stream.setparams((1,2,8000,0,"NONE",""))
            stream.writeframes(bytes(int(duration*16000)))
        try: audio(f.read_bytes(),"wav",True)
        except ValueError as error: assert ("清晰声音" if duration==3 else "3 分钟") in str(error)
        else: raise AssertionError("An invalid or silent recording produced text")
    with io.BytesIO() as memory:
        with wave.open(memory,"wb") as stream:
            stream.setparams((1,2,16000,0,"NONE",""))
            prng=random.Random(149)
            pcm=array.array("h",(prng.randint(-3200,3200) for _ in range(16000*6)))
            stream.writeframes(pcm)
        try: audio(memory.getvalue(),"wav",True)
        except ValueError as error: assert "有效英文" in str(error)
        else: raise AssertionError("Review recognition on the synthetic white noise sample")
    try: audio(b"not audio","mp3")
    except ValueError: pass
    else: raise AssertionError("Invalid file accepted")
    report={"transcript":text,"expected":reference.strip(),"sameNormalizedWords":words(text)==words(reference),
            "wordCount":len(words(text)),"seconds":clips}
    (folder/"media.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf8")
    print("PASS: PDF page order and range, malformed files, duration, silence, noise sample, four audio formats.")
    print("Whisper",report)

if __name__=="__main__":
    main()
