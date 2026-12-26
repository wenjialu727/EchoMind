"""Temporary on-device workflow mirror for Windows. Run python Tools/trial.py --test or open the trial."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import json, secrets, subprocess, sys, time, webbrowser

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "Tools"
DEMO = "We see the river bank. Planes take off now."


def engine():
    cmd = ["docker", "run", "-i", "--rm", "--pull=never", "--network", "none",
           "--tmpfs", "/tmp:exec", "-e", "HOME=/tmp", "-w", "/work"]
    for name in ("Core", "Resources/Learning.json", "Resources/Starter.json", "Tools/Trial"):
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
    exchange("save", **at, choice="bank.shore")
    phrase = exchange("select", **at, line=1, first=1, last=2)
    assert phrase["focus"][1] == "take off" and len(phrase["options"]) == 3
    saved = exchange("save", **at, choice="take-off.flight")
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
    personal = exchange("create", text="The lantern flickered.")["revision"]["id"]
    assert not exchange("select", revision=personal, line=0, first=1)["options"]
    exchange("save", revision=personal, meaning="灯笼")
    assert not exchange("review")["options"]
    assert exchange("reveal")["correct"] == "灯笼"
    assert not exchange("answer", remembered=False)["result"]["success"]
    print("PASS: 2 versions, exact source, 2 reloads, phrase, choice, duplicate rejection, custom recall.")


def serve(child):
    route = "/" + secrets.token_urlsafe(24)
    html = (TOOLS / "trial.html").read_bytes()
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
            self.send_header("Content-Security-Policy", "default-src 'none'; connect-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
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
                if not 0 < size <= 300000:
                    return self.send_error(413)
                command = json.loads(self.rfile.read(size))
                response = send(child, command)
                self.write_body(json.dumps(response).encode(), "application/json")
            except (ValueError, TypeError):
                self.send_error(400)

    with HTTPServer(("127.0.0.1", 0), Handler) as server:
        server.timeout = 1
        host = f"127.0.0.1:{server.server_port}"
        origin = "http://" + host
        print("仅本机试用，20 分钟无操作或关闭此窗口即结束，试用记录不保留。")
        print(origin + route, flush=True)
        if "--no-browser" not in sys.argv:
            webbrowser.open(origin + route)
        while child.poll() is None and time.monotonic() - last_request < 20 * 60:
            server.handle_request()


if __name__ == "__main__":
    process = engine()
    try:
        send(process, {"action":"load"})
        if "--test" in sys.argv:
            check(process)
        else:
            serve(process)
    except KeyboardInterrupt:
        pass
    finally:
        process.stdin.close()
        process.wait(timeout=15)
