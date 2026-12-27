"""Temporary on-device workflow mirror for Windows. Run python Tools/trial.py --test or open the trial."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from http.client import HTTPException
from pathlib import Path
from contextlib import ExitStack
from threading import Lock
import base64, io
import json, secrets, subprocess, sys, time, webbrowser

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "Tools"
sys.path.insert(0, str(ROOT / "Server"))
from local_model import local_model
DEMO = "We see the river bank. Planes take off now."


def engine():
    cmd = ["docker", "run", "-i", "--rm", "--pull=never", "--network", "none",
           "--tmpfs", "/tmp:exec", "-e", "HOME=/tmp", "-e", "TZ=Asia/Shanghai", "-w", "/work"]
    for name in ("Core", "Resources/Learning.json", "Resources/Starter.json", "Resources/English.elex", "Resources/Exam.json", "Tools/Trial"):
        cmd += ["--mount", f"type=bind,src={ROOT / name},dst=/work/{name},readonly"]
    cmd += ["swift:6.1.2-noble", "bash", "-ec",
            "swiftc Core/*.swift Tools/Trial/main.swift -o /tmp/trial; exec /tmp/trial"]
    return subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, cwd=ROOT)


def send(child, command):
    child.stdin.write(json.dumps(command).encode("utf-8") + b"\n")
    child.stdin.flush()
    line = child.stdout.readline()
    if not line:
        raise RuntimeError("The Swift process stopped. Check the Docker output.")
    return json.loads(line)


def check_selections(child):
    """Two tabs select identical text on different lines of the same revision."""
    revision = send(child, dict(action="create", text="The bank opened. A river bank."))["revision"]["id"]
    first = send(child, dict(action="select", revision=revision, line=0, first=1))
    other = send(child, dict(action="select", revision=revision, line=1, first=2))
    assert first["selectionID"] != other["selectionID"]
    save = dict(action="save", revision=revision)
    for wrong in (dict(choice="bank.finance"), dict(selectionID=first["selectionID"],choice="bank.finance"),
                  dict(selectionID=first["selectionID"],meaning="金融机构")):
        assert "error" in send(child, {**save, **wrong})
    right = {**save, "selectionID":other["selectionID"], "choice":"bank.shore"}
    saved = send(child, right)
    assert not saved["lines"][0]["words"][1]["tagged"] and saved["lines"][1]["words"][2]["tagged"]
    assert "error" in send(child, right)
    again = send(child, dict(action="select", revision=revision, line=0, first=1))
    assert "error" in send(child, {**save, "selectionID":first["selectionID"], "meaning":"过期"})
    send(child, {**save, "selectionID":again["selectionID"], "meaning":"金融机构"})
    cards = send(child, dict(action="reopen"))["cards"]
    recorded = {(c["meaning"],s["line"]) for c in cards for s in c["sources"] if s["revision"]==revision}
    assert recorded == {("金融机构","0"),("河岸","1")}, recorded
    print("PASS: missing, stale and reused selection IDs rejected, valid saves reopened at exact positions.")


def check(child):
    def exchange(action, **data):
        value = send(child, dict(action=action, **data))
        if "error" in value:
            raise ValueError(value["error"])
        return value
    initial = exchange("create", title="Airport", text=DEMO)["revision"]["id"]
    at = dict(revision=initial)
    first = exchange("select", **at, line=0, first=4)
    assert first["focus"][1] == "bank" and len(first["options"]) == 2
    exchange("save", **at, selectionID=first["selectionID"], choice="bank.shore")
    phrase = exchange("select", **at, line=1, first=1, last=2)
    assert phrase["focus"][1] == "take off" and len(phrase["options"]) == 3
    saved = exchange("save", **at, selectionID=phrase["selectionID"], choice="take-off.flight")
    assert saved["due"] == 2 and len(saved["cards"]) == 2
    changed = exchange("edit", **at, title="Airport", text="The flight was delayed.")
    assert changed["revision"]["number"] == 2
    reopened = exchange("reopen")
    source = reopened["cards"][0]["sources"][0]
    past = exchange("load", revision=source["revision"])
    assert not past["latest"] and past["revision"]["body"] == DEMO
    assert past["lines"][1]["words"][1]["tagged"] and past["lines"][1]["words"][2]["tagged"]
    quiz = exchange("review")
    assert quiz["focus"] == ["Planes ", "take off", " now."]
    result = exchange("answer", choice="take-off.flight")
    assert result["result"]["success"] and result["due"] == 1
    assert "error" in send(child, {"action": "answer", "choice": "take-off.remove"})
    assert exchange("reopen")["answers"] == 1
    decoded = exchange("decode", raw=base64.b64encode(b"\xef\xbb\xbfThe lantern flickered.").decode())
    imported = exchange("create", text=decoded["text"], raw="The lantern flickerecl.", kind="image")
    assert len(imported["versions"]) == 2 and imported["revision"]["number"] == 2
    details = exchange("select", revision=imported["revision"]["id"], line=0, first=1)
    assert "灯笼" in details["options"][0]["meaning"] and details["entries"][0]["sound"]
    assert details["context"]["start"] == 4 and details["context"]["term"] == "lantern"
    personal = exchange("create", text="The qzxvplorn flickered.")["revision"]["id"]
    unknown = exchange("select", revision=personal, line=0, first=1)
    assert not unknown["options"]
    exchange("save", revision=personal, selectionID=unknown["selectionID"], meaning="灯笼")
    assert not exchange("review")["options"]
    assert exchange("reveal")["correct"] == "灯笼"
    assert not exchange("answer", remembered=False)["result"]["success"]
    print("PASS: imports, dictionary, context anchor, history, reloads, phrase, choice, duplicate rejection, recall.")
    plan = dict(mode="exam", book="combined", limit=2, preferred=1, pace="regular", spelling=False)
    settings = exchange("configure", plan=plan)
    assert settings["agenda"]["total"] == 5687 and settings["due"] == 2
    assert exchange("browse", kind="advanced", text="hypothesis")["entries"][0]["term"] == "hypothesis"
    assert exchange("review")["lesson"]["item"]["sense"]["term"] == "address"
    exchange("reveal")
    assert exchange("reopen")["agenda"]["resumed"]
    assert exchange("review")["lesson"]["revealed"]
    attempt = exchange("answer",kind="unknown")
    assert attempt["agenda"]["weak"] == 1 and attempt["due"] == 1
    assert exchange("practice",kind="spelling")["lesson"]["format"] == "spelling"
    assert exchange("answer",text="Address")["agenda"]["corrected"] == 1
    assert exchange("review")["lesson"]["item"]["sense"]["term"] == "hypothesis"
    exchange("reveal")
    assert exchange("answer",kind="known")["due"] == 0
    tomorrow = exchange("tomorrow")["agenda"]
    assert tomorrow["fresh"] == 2 and tomorrow["due"] == 2
    recall = exchange("review")["lesson"]
    assert recall["format"] == "recall" and recall["item"]["sense"]["term"] == "address"
    assert not recall["revealed"] and not recall["hinted"]
    print("PASS: book search, resume after reveal, self-rating, practice isolation and next-day due before new.")
    # Exercise the complete interval ladders against the real persistence and next-day clock.
    from datetime import date
    for group, term, pace, gaps in [
        ("basic", "address", "regular", [1, 3, 7, 14, 30, 30]),
        ("advanced", "hypothesis", "intensive", [2, 4, 7, 15, 15]),
    ]:
        review_only = dict(plan, book=group, limit=0, preferred=0, spelling=True, pace=pace)
        state = exchange("configure", plan=review_only)
        if group == "basic":
            # The recall prompt already showed "address". Switching to spelling
            # today is assisted, so the independent ladder starts tomorrow.
            switched = exchange("review")
            assert switched["lesson"]["format"] == "spelling" and switched["seen"]
            assert switched["lesson"]["item"]["sense"]["id"] == recall["item"]["sense"]["id"]
            assisted = exchange("answer", text=term)
            row = assisted["result"]["attempt"]
            assert row["success"] and row["detail"]["answerSeen"] and not row["detail"]["hinted"]
            assert row["streak"] == 0 and assisted["agenda"]["weak"] == 1 and assisted["due"] == 0
            now = date.fromisoformat(assisted["agenda"]["date"])
            assert (date.fromisoformat(assisted["next"]) - now).days == 1
            state = exchange("tomorrow")
            print("PASS: switching visible recall to spelling counts as assisted, streak 0, due in 1 day.")
        for level, gap in enumerate(gaps, start=1 if group == "basic" else 2):
            assert state["agenda"]["fresh"] == 0 and state["agenda"]["due"] == 1
            review = exchange("review")
            task = review["lesson"]
            assert not review["seen"] and not task["hinted"]
            assert task["format"] == "spelling" and task["item"]["sense"]["term"] == term
            result = exchange("answer", text=term)
            assert result["due"] == 0 and result["result"]["success"]
            assert result["result"]["attempt"]["streak"] == min(5, level)
            now = date.fromisoformat(result["agenda"]["date"])
            actual = (date.fromisoformat(result["next"]) - now).days
            assert actual == gap, (term, pace, level, gap, actual)
            for elapsed in range(1, gap + 1):
                state = exchange("tomorrow")
                assert state["due"] == int(elapsed == gap)
            state = exchange("reopen")
        exchange("review")
        exchange("reveal")
        helped = exchange("answer", text=term)
        assert helped["status"] == "提示后答对" and helped["agenda"]["weak"] == 1
        assert exchange("tomorrow")["due"] == 1
        exchange("review")
        failed = exchange("answer", text="incorrect")
        assert not failed["result"]["success"] and exchange("tomorrow")["due"] == 1
    print("PASS: steady and intensive intervals, overdue return, daily boundaries, caps, hint and mistake resets.")
    check_selections(child)
    if "--coverage" in sys.argv:
        import csv
        with open(sys.argv[sys.argv.index("--coverage")+1], encoding="utf-8-sig") as f:
            words = sorted({x["lookup"].strip().lower() for x in csv.DictReader(f)})
        stats = exchange("coverage", text="\n".join(words))
        print("Swift lookup:", len(words), stats)


def recognize(encoded):
    from PIL import Image
    from rapidocr_onnxruntime import RapidOCR
    data = base64.b64decode(encoded, validate=True)
    with Image.open(io.BytesIO(data)) as image:
        if image.format != "PNG" or max(image.size) > 2400:
            raise ValueError()
    result, _ = RapidOCR(intra_op_num_threads=3, inter_op_num_threads=1)(data)
    lines = []
    for box, word, _ in result or []:
        y = sum(p[1] for p in box) / 4
        height = max(p[1] for p in box) - min(p[1] for p in box)
        if lines and abs(y - lines[-1][0]) < height * 0.45:
            lines[-1][1].append(word)
        else:
            lines.append((y, [word]))
    text = "\n".join(" ".join(row) for _, row in lines)
    if not text or len(text) > 20000 or not any(c.isascii() and c.isalpha() for c in text):
        raise ValueError()
    return text


def context_error(error, request):
    if isinstance(error, TimeoutError):
        note = "本机模型响应超时。"
    elif isinstance(error, (ValueError, TypeError, RecursionError)):
        note = "这次没有得到可靠结果。"
    else:
        note = "本机语言服务暂时不可用。"
    if isinstance(request, dict) and request.get("mode") == "translate":
        return note + "可稍后重试，或继续阅读。"
    return note + "可手选释义或填写本句义。"


def serve(child, resources):
    ai = None
    swift_lock, ai_lock, ocr_lock, media_lock = Lock(), Lock(), Lock(), Lock()

    def respond(command):
        nonlocal ai
        if command["action"] in ("pdf","audio","transcribe"):
            from trial_media import process
            if not media_lock.acquire(False):
                return {"error":"上个文件还在处理，请稍后重试。"}
            try:
                result = process(command)
                if result.get("action") == "joinPages":
                    with swift_lock: return send(child,result)
                return result
            except ValueError as error:
                return {"error":str(error)}
            finally:
                media_lock.release()
        if command["action"] == "context":
            if not ai_lock.acquire(False):
                return {"error": "上个请求仍在计算，请稍后重试。"}
            try:
                if ai is None:
                    ai = resources.enter_context(local_model())
                return ai.handle(command["input"])
            except (RuntimeError, ValueError, OSError, KeyError, TypeError, IndexError, HTTPException) as error:
                return {"error":context_error(error, command.get("input"))}
            finally:
                ai_lock.release()
        if command["action"] == "ocr":
            try:
                with ocr_lock:
                    return {"text":recognize(command["raw"])}
            except Exception:
                return {"error":"无法识别图片。请检查图片方向、清晰度和本机 RapidOCR 环境。"}
        with swift_lock:
            return send(child, command)
    route = "/" + secrets.token_urlsafe(24)
    html = (TOOLS / "trial.html").read_bytes().replace(b"__PLANNER__", (TOOLS / "planner.js").read_bytes())
    html = html.replace(b"__MEDIA__", (TOOLS / "media.js").read_bytes())
    demo = ROOT/"build/probes/flight.m4a"
    source = base64.b64encode(demo.read_bytes()) if demo.is_file() and demo.stat().st_size < 1024*1024 else b""
    html = html.replace(b"__DEMO_AUDIO__", source)
    last_request = time.monotonic()
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def write_body(self, body, kind):
            nonlocal last_request
            last_request = time.monotonic()
            self.send_response(200)
            self.send_header("Content-Type", kind + "; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("Content-Security-Policy", "default-src 'none'; connect-src 'self'; img-src blob: data:; media-src blob:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path != route or self.headers.get("Host") != host:
                return self.send_error(404)
            self.write_body(html, "text/html")

        def do_POST(self):
            if self.headers.get("Origin") != origin or self.headers.get("Host") != host or self.path != route:
                return self.send_error(403)
            try:
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= 29000000:
                    return self.send_error(413)
                command = json.loads(self.rfile.read(size))
                response = respond(command)
                self.write_body(json.dumps(response).encode(), "application/json")
            except (ValueError, TypeError, KeyError):
                self.send_error(400)

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.timeout = 1
        host = f"127.0.0.1:{server.server_port}"
        origin = "http://" + host
        print("仅本机试用，20 分钟无操作或关闭此窗口即结束，试用记录不保留。")
        if "--browser-test" in sys.argv or "--quality-test" in sys.argv:
            checks = "trial_quality.cjs" if "--quality-test" in sys.argv else "trial_browser.cjs"
            test = subprocess.Popen(["node", str(TOOLS / checks), origin + route])
            while test.poll() is None:
                server.handle_request()
            raise SystemExit(test.returncode)
        print(origin + route, flush=True)
        if "--no-browser" not in sys.argv:
            webbrowser.open(origin + route)
        while child.poll() is None and time.monotonic() - last_request < 20 * 60:
            server.handle_request()


if __name__ == "__main__":
    if not all((ROOT / "Resources" / name).exists() for name in ["English.elex","Exam.json"]):
        subprocess.run([sys.executable, str(TOOLS / "build_lexicon.py")], check=True)
    process = engine()
    try:
        send(process, {"action":"load"})
        if "--test" in sys.argv:
            check(process)
        else:
            with ExitStack() as stack:
                serve(process, stack)
    except KeyboardInterrupt:
        pass
    finally:
        process.stdin.close()
        process.wait(timeout=15)
