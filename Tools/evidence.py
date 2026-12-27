"""Check downloaded iOS Actions artifacts and index their original screenshots."""
from pathlib import Path
from html import escape
from zipfile import ZipFile
import base64, json, re, subprocess, sys

ROOT = Path(__file__).resolve().parents[1]
SCENES = {"01-reader": "阅读样文", "sense-river": "bank · 河岸", "sense-money": "bank · 银行",
          "sense-plane": "take off · 起飞", "sense-jacket": "take off · 脱下"}
JOURNEY = {"10-home": "01　阅读首页", "11-editor": "02　新建英文材料", "12-reading": "03　点词阅读",
           "13-meaning": "04　确认本句义", "14-marked": "05　收藏单词和短语", "15-edited": "06　保存版本 V2",
           "16-book": "07　重启查看生词本", "17-source": "08　回到 V1 的原句", "18-quiz": "09　原句辨义",
           "19-answer": "10　核对结果", "20-progress": "11　重启核对进度",
           "21-correction": "12　错答与订正", "22-finished": "13　查看完成记录"}
IMPORTS = {"30-original":"01　对照导入的原图","31-processed":"02　旋转与裁切","32-ocr":"03　核对 OCR 初稿",
           "33-corrected":"04　校对后保存 V2","34-raw":"05　重启回看 V1","35-txt":"06　导入 UTF-8 文本",
           "36-lexicon":"07　离线查 lantern","37-context":"08　语境建议与离线处理",
           "38-confirm":"09　手动确认词义","39-translation":"10　单句翻译"}
PLAN = {"40-plan":"01　设置混合学习计划","41-agenda":"02　查看今日任务","42-linked":"03　从自己的例句开始",
        "43-rating":"04　翻卡自评","44-weak":"05　标为待巩固","45-retry":"06　用原句再练一次",
        "46-stats":"07　核对首答与订正","47-resume":"08　重启后继续","48-restored":"09　恢复翻卡进度",
        "49-spell":"10　看提示练拼写","50-spelled":"11　核对拼写结果","51-books":"12　浏览考试词书",
        "52-switched":"13　换书保留今日进度"}
MEDIA = {"60-listen":"01　试听英语音频","61-paused":"02　核对播放进度","62-whisper":"03　生成离线初稿",
         "63-segment":"04　选择原声片段","64-audio-mark":"05　确认原句中的词义","65-hear-again":"06　重启后听原声复习",
         "66-source":"07　从答案回到原文","67-pages":"08　选取 PDF 页码","68-lecture":"09　校对两页讲义",
         "69-pdf-read":"10　阅读与来源","70-scan-warning":"11　遇到扫描页","71-silence":"12　拒绝静音转写"}
PATH = {"80-sample":"01　从四句样文开始","81-shore":"02　沿着河岸走","82-finance":"03　到银行换钱",
        "83-pair":"04　一个词，两张卡","84-today":"05　今天复习两项","85-question":"06　在原句里辨义",
        "86-miss":"07　查看答错的原因","87-original":"08　定位到原句","88-fixed":"09　当场订正",
        "89-another":"10　换一个语境","90-done":"11　完成今日学习","91-empty":"12　重启与搜索恢复"}
RECOVERY = {"92-large":"放大字号 · 阅读首页","93-restored":"撤销清空 · 恢复正文"}
STEPS = {**PATH, **MEDIA, **PLAN, **IMPORTS, **JOURNEY}
INPUTS = ["Tools/prepare_speech.py","Tools/build_lexicon.py","Tools/Usage.tsv","Tools/simulator_model.sh","Server/bridge.py",
          "Core", "CoreTests", "App", "AppTests", "UITests", "Resources", "project.yml",
          "Tools/ios.sh", "Tools/narration.txt", "Package.swift", ".github/workflows/ios.yml"]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def inspect(run, layout, revision, tour=None):
    folder = run / ("Evidence-" + layout)
    data = folder / "build"
    lines = (data / "revision.txt").read_text(encoding="utf-8").splitlines()
    require(lines[0] == revision and lines[-1].endswith(layout), f"Wrong {layout} build")
    require((folder / "EchoMind.xcodeproj/project.pbxproj").is_file(), "Missing project")
    tests = (data / "tests.log").read_text(encoding="utf-8")
    for marker in ["testExampleRound","testLargerTextAndUndo","testListenAndReturn","testLecturePages",
                   "testBlankPDFPreservesEditor","testInvalidAudioAndSilence",
                   "testDailyStudy", "testShippedBooksAreUniqueAndResolvable", "testBundledReading", "testFourMeaningsAndReturn", "testLearningJourney",
                   "testImportPhoto", "testImportText", "testProductionIndex", "testExtendedVocabularyIsBundled"]:
        require(re.search(marker + r".*passed", tests), f"{layout} missing {marker}")
    require("PROBE WHISPER " in tests and "PROBE MEDIA " in tests, "Missing recognition evidence")
    require(all(tag in tests for tag in ("PROBE PATH","PROBE RELOAD","PROBE UNDO","PROBE LOOP")), "Missing continuous journey")
    require(re.search(r"\*\* TEST (?:EXECUTE )?SUCCEEDED \*\*", tests)
            and "No symbol named" not in tests, f"{layout} test failure")
    if layout == "regular":
        require("BUILD SUCCEEDED" in (data / "release.log").read_text(encoding="utf-8"), "Release failed")
    captures = data / "captures"
    found = {}
    scenes = {**STEPS, **RECOVERY, **SCENES}
    for test in json.loads((captures / "manifest.json").read_text(encoding="utf-8")):
        for record in test["attachments"]:
            for scene in scenes:
                if not record["suggestedHumanReadableName"].startswith(scene + "_"):
                    continue
                image = captures / record["exportedFileName"]
                require(image.resolve().parent == captures.resolve() and
                        image.suffix.lower() in {".png", ".jpg", ".jpeg"} and image.stat().st_size > 0,
                        f"Invalid image for {scene}")
                require(not record.get("isAssociatedWithFailure") and scene not in found, f"Review {scene}")
                found[scene] = escape(image.relative_to(run).as_posix())
    require(found.keys() == scenes.keys(), f"{layout} missing {scenes.keys() - found.keys()}")
    device = escape(" · ".join(lines[1:]))
    print(device, len(found), "screens")
    if tour is not None:
        images = []
        for key in STEPS:
            png = run / found[key]
            mime = "png" if png.suffix.lower() == ".png" else "jpeg"
            images.append(f"data:image/{mime};base64," + base64.b64encode(png.read_bytes()).decode())
        tour[layout] = {"device": lines[-1].rsplit(" ", 1)[0], "images":images,
                        "context": "PROBE CONTEXT 37-context translation=" in tests,
                        "translate": "PROBE CONTEXT 39-translation translation=" in tests}
        checks = [ln for ln in tests.splitlines() if "PROBE " in ln]
        print("\n".join(checks))
        print("Skipped checks:", len(re.findall(r"Test Case .* skipped ",tests)))
    def cards(items):
        return "".join(f'<a href="{found[key]}"><img loading="lazy" src="{found[key]}" alt="{label}">{label}</a>'
                       for key, label in items.items())
    return (f'<h2>{device}</h2><section>{cards(PATH)}</section>'
            f'<details open><summary>字号与编辑恢复 · 2 张</summary><section>{cards(RECOVERY)}</section></details>'
            f'<details><summary>试听、讲义与异常 · 12 张</summary><section>{cards(MEDIA)}</section></details>'
            f'<details><summary>每日学习 · 13 张</summary><section>{cards(PLAN)}</section></details>'
            f'<details><summary>导入和语境回归 · 10 张</summary><section>{cards(IMPORTS)}</section></details>'
            f'<details><summary>学习流程回归 · 13 张</summary><section>{cards(JOURNEY)}</section></details>'
            f'<details><summary>样文回归检查 · 5 张</summary><section>{cards(SCENES)}</section></details>')


def main(run):
    simulator = run / "Simulator"
    revision = (simulator / "revision.txt").read_text(encoding="utf-8").splitlines()[0]
    require(re.fullmatch("[a-f0-9]{40}", revision), "Invalid revision")
    subprocess.run(["git", "diff", "--exit-code", "--stat", revision, "--", *INPUTS], cwd=ROOT, check=True)
    with ZipFile(simulator / "EchoMind-Simulator.zip") as app:
        require({"EchoMind.app/EchoMind", "EchoMind.app/Starter.json","EchoMind.app/Learning.json"}.issubset(app.namelist())
                and app.testzip() is None, "Invalid simulator archive")
        require("EchoMind.app/Frameworks/whisper.framework/whisper" in app.namelist(), "Missing recognizer")
        require(not any(n.endswith((".aiff",".m4a")) for n in app.namelist()), "Debug fixture in Release")
        for name in ("ggml-tiny.en-q5_1.bin","Whisper-LICENSE.txt","WhisperCpp-LICENSE.txt","Learning.json", "Starter.json","Exam.json","English.elex","ECDICT-LICENSE.txt"):
            require(app.read("EchoMind.app/" + name) == (ROOT / "Resources" / name).read_bytes(), "Resource mismatch")
    tour = {"commit":revision[:7], "titles":[v.split("　",1)[1] for v in STEPS.values()]}
    sections = "".join(inspect(run, layout, revision, tour) for layout in ("regular", "compact"))
    template = (ROOT / "Tools/tour.html").read_text(encoding="utf-8")
    (run / "replay.html").write_text(template.replace("__CAPTURES__", json.dumps(tour, ensure_ascii=False)
        .replace("<", r"\u003c")), encoding="utf-8")
    page = """<!DOCTYPE html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>EchoMind · 模拟器实测</title>
<style>
body{background:#f5f7f3;color:#123d35;max-width:1400px;margin:36px auto;padding:0 20px;font:15px system-ui}
h1{letter-spacing:-1px} h2{font-size:16px;margin:32px 0 14px} p{line-height:1.7;overflow-wrap:anywhere}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(208px,100%),1fr));gap:18px}
a{color:inherit;text-decoration:none;display:block;text-align:center;font-weight:600} a:hover{color:#06836d}
img{width:100%;display:block;border-radius:18px;margin-bottom:12px;box-shadow:0 3px 12px #153e3410}
summary{padding:18px 0;cursor:pointer}h2{border-top:1px solid #cddecf;padding-top:20px}
</style><h1>EchoMind · 候选版模拟器实测</h1><p>点击查看原图。自编音频、文字 PDF、PNG 与 TXT 使用正式文件读取路径，未自动操作系统选择器。语境服务是否返回结果请以各设备截图和日志为准。</p>"""
    (run / "index.html").write_text(page + f"<code>{revision}</code>" + sections + "</html>", encoding="utf-8")
    print("Verified", revision, run / "index.html", run / "replay.html")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
