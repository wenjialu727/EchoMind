"""Optional, manually started single-user DeepSeek bridge. Never started by CI or the demo."""
import argparse
from decimal import Decimal
import threading
from bridge import Bridge, DeepSeek, server


class Limit:
    """Reserve a slot before a network operation. A failed request consumes its slot."""
    def __init__(self, calls):
        if not 1 <= calls <= 10:
            raise ValueError("Expected 1–10 requests")
        self.remaining = calls
        self.total = Decimal(0)
        self.lock = threading.Lock()

    def reserve(self, messages):
        with self.lock:
            if self.remaining <= 0:
                raise RuntimeError("Budget exhausted")
            self.remaining -= 1

    def record(self, model, usage):
        with self.lock:
            self.total += Decimal(2 * usage["prompt_tokens"] + 8 * usage["completion_tokens"]) / 1000000
            if ("flash" not in model.lower() or usage["prompt_tokens"] > 3000 or usage["completion_tokens"] > 240):
                self.remaining = 0
                raise RuntimeError("Unexpected upstream limits")
            print(f"Remaining attempts {self.remaining}, estimated upper cost CNY {self.total:.6f}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Paid API. Confirm current provider prices before use.")
    parser.add_argument("--approved-calls", type=int, choices=range(1,11), required=True)
    count = parser.parse_args().approved_calls
    if input(f"Authorize up to {count} paid requests on this computer? Type YES to start: ") != "YES":
        raise SystemExit("Not started")
    cap = Limit(count)
    with server(Bridge(DeepSeek(cap.reserve,cap.record))) as httpd:
        print("DeepSeek bridge on 127.0.0.1:8765. Press Ctrl+C to exit.", flush=True)
        httpd.serve_forever()
