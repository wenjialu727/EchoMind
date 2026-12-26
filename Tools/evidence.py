"""Check downloaded iOS Actions artifacts and index their original screenshots."""
from pathlib import Path
from html import escape
from zipfile import ZipFile
import json, re, subprocess, sys

ROOT = Path(__file__).resolve().parents[1]
SCENES = {"01-reader": "阅读样文", "sense-river": "bank · 河岸", "sense-money": "bank · 银行",
          "sense-plane": "take off · 起飞", "sense-jacket": "take off · 脱下"}
INPUTS = ["Core", "CoreTests", "App", "AppTests", "UITests", "Resources", "project.yml",
          "Tools/ios.sh", "Package.swift", ".github/workflows/ios.yml"]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def inspect(run, layout, revision):
    folder = run / ("Evidence-" + layout)
    data = folder / "build"
    lines = (data / "revision.txt").read_text(encoding="utf-8").splitlines()
    require(lines[0] == revision and lines[-1].endswith(layout), f"Wrong {layout} build")
    require((folder / "EchoMind.xcodeproj/project.pbxproj").is_file(), "Missing project")
    tests = (data / "tests.log").read_text(encoding="utf-8")
    for marker in ["testBundledReading", "testFourMeaningsAndReturn"]:
        require(re.search(marker + r".*passed", tests), f"{layout} missing {marker}")
    require(re.search(r"\*\* TEST (?:EXECUTE )?SUCCEEDED \*\*", tests)
            and "No symbol named" not in tests, f"{layout} test failure")
    if layout == "regular":
        require("BUILD SUCCEEDED" in (data / "release.log").read_text(encoding="utf-8"), "Release failed")
    captures = data / "captures"
    found = {}
    for test in json.loads((captures / "manifest.json").read_text(encoding="utf-8")):
        for record in test["attachments"]:
            for scene in SCENES:
                if not record["suggestedHumanReadableName"].startswith(scene + "_"):
                    continue
                image = captures / record["exportedFileName"]
                require(image.resolve().parent == captures.resolve() and
                        image.suffix.lower() in {".png", ".jpg", ".jpeg"} and image.stat().st_size > 0,
                        f"Invalid image for {scene}")
                require(not record.get("isAssociatedWithFailure") and scene not in found, f"Review {scene}")
                found[scene] = escape(image.relative_to(run).as_posix())
    require(found.keys() == SCENES.keys(), f"{layout} missing {SCENES.keys() - found.keys()}")
    device = escape(" · ".join(lines[1:]))
    print(device, len(found), "screens")
    cards = "".join(f'<a href="{found[key]}"><img src="{found[key]}" alt="{label}">{label}</a>'
                    for key, label in SCENES.items())
    return f'<h2>{device}</h2><section>{cards}</section>'


def main(run):
    simulator = run / "Simulator"
    revision = (simulator / "revision.txt").read_text(encoding="utf-8").splitlines()[0]
    require(re.fullmatch("[a-f0-9]{40}", revision), "Invalid revision")
    subprocess.run(["git", "diff", "--exit-code", "--stat", revision, "--", *INPUTS], cwd=ROOT, check=True)
    with ZipFile(simulator / "EchoMind-Simulator.zip") as app:
        require({"EchoMind.app/EchoMind", "EchoMind.app/Starter.json"}.issubset(app.namelist())
                and app.testzip() is None, "Invalid simulator archive")
    sections = "".join(inspect(run, layout, revision) for layout in ("regular", "compact"))
    page = """<!DOCTYPE html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>EchoMind · 模拟器实测</title>
<style>
body{background:#f5f7f3;color:#123d35;max-width:1400px;margin:36px auto;padding:0 20px;font:15px system-ui}
h1{letter-spacing:-1px} h2{font-size:16px;margin:32px 0 14px} p{line-height:1.7;overflow-wrap:anywhere}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(208px,100%),1fr));gap:18px}
a{color:inherit;text-decoration:none;display:block;text-align:center;font-weight:600} a:hover{color:#06836d}
img{width:100%;display:block;border-radius:18px;margin-bottom:12px;box-shadow:0 3px 12px #153e3410}
</style><h1>EchoMind · 模拟器实测</h1><p>点选截图可查看原图。样文的四条释义均由人工标注。</p>"""
    (run / "index.html").write_text(page + f"<code>{revision}</code>" + sections + "</html>", encoding="utf-8")
    print("Verified", revision, run / "index.html")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
