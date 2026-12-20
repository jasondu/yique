from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import subprocess
import threading
import time
import sys

calls = Counter()
errors = []


class Mock(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        try:
            assert self.path == "/v1/chat/completions"
            data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert set(data) == {"model", "messages", "stream"}
            assert len(data["messages"]) == 1
            assert data["messages"][0]["role"] == "user"
            assert data["messages"][0]["content"].endswith("Could you check this again?")
            assert "Authorization" not in self.headers
            model = data["model"]
            calls[model] += 1
            if model == "second":
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                self.wfile.write(b'data: {"choices":[{"delta":{"content":"sec"}}]}\n\n')
                self.wfile.flush()
                time.sleep(0.9)
                self.wfile.write(b'data: {"choices":[{"delta":{"content":"ond"}}]}\n\ndata: [DONE]\n\n')
                return
            if model == "slow" and calls[model] == 1:
                if desktop:
                    # Exercise the app's actual 40-second request timeout after OCR.
                    time.sleep(44)
                    return
                time.sleep(0.4)
                self.send_error(429)
                return
            if model == "redirect":
                self.send_response(307)
                self.send_header("Location", "/not-allowed")
                self.end_headers()
                return
            if model == "auth":
                self.send_error(401)
                return
            if model in ["cancel", "timeout"]:
                time.sleep(1)
            self.send_response(200)
            if model in ["sse", "broken"]:
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                for word in ["你", "好"]:
                    payload = json.dumps({"choices": [{"delta": {"content": word}}]}, ensure_ascii=False)
                    self.wfile.write(("data: " + payload + "\r\n\r\n").encode())
                if model == "sse":
                    self.wfile.write(b"data: [DONE]\n\n")
            else:
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps({"choices": [{"message": {"content": model}, "finish_reason": "stop"}]}).encode())
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:
            errors.append(type(exc).__name__)
            self.send_error(500)


with ThreadingHTTPServer(("127.0.0.1", 0), Mock) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    desktop = "--desktop" in sys.argv
    editor = "--editor" in sys.argv
    args = ["--desktop"] if desktop else (["--editor"] if editor else [])
    subprocess.run([".build/regression", *args, str(server.server_port)], timeout=90, check=True)
    server.shutdown()
assert not errors, errors
expected = Counter(sse=1, slow=2)
if editor:
    expected = Counter(first=2, second=2, temporary=1, default=1, fixed=1)
elif not desktop:
    expected.update(broken=1, auth=1, redirect=1, cancel=1, timeout=1)
assert calls == expected, calls
print("PASS  loopback request bodies and exact per-model request counts", dict(calls))
