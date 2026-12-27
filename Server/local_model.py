"""Isolated Ollama child for the Windows trial. Requires a preinstalled model."""
from contextlib import contextmanager
import http.client
import os
import shutil
import socket
import subprocess
import time

from bridge import Bridge, Local


@contextmanager
def local_model():
    executable = shutil.which("ollama")
    if not executable:
        raise RuntimeError("Ollama is not installed")
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    env = {k: v for k, v in os.environ.items() if k not in ("DEEPSEEK_API_KEY", "OLLAMA_HOST")}
    env.update(OLLAMA_HOST=f"127.0.0.1:{port}", OLLAMA_NO_CLOUD="1", OLLAMA_KEEP_ALIVE="3m")
    with subprocess.Popen([executable, "serve"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)) as proc:
        try:
            for _ in range(70):
                if proc.poll() is not None:
                    raise RuntimeError("Cannot start local model")
                conn = http.client.HTTPConnection("127.0.0.1", port, timeout=1)
                try:
                    conn.request("GET", "/api/tags")
                    if b"qwen2.5:3b" not in conn.getresponse().read():
                        raise RuntimeError("The local qwen2.5:3b model is not installed")
                    break
                except OSError:
                    time.sleep(0.15)
                finally:
                    conn.close()
            else:
                raise RuntimeError("Model startup timed out")
            yield Bridge(Local(port))
        finally:
            proc.terminate()


if __name__ == "__main__":
    import examples
    with local_model() as engine:
        for i, (_, _, expected) in enumerate(examples.CASES):
            try:
                reply = engine.handle(examples.request(i))
                print(i, reply.get("choice", reply["status"]) == expected, reply, flush=True)
            except (ValueError, RuntimeError, OSError) as error:
                print(i, type(error).__name__, flush=True)
