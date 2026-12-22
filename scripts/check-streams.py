"""Exercise AVPlayer handoff and HTTP resume without an external source."""
import io
import os
import subprocess
import threading
import time
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def silence(seconds=14):
    out = io.BytesIO()
    with wave.open(out, "wb") as file:
        file.setparams((1, 2, 44100, 0, "NONE", ""))
        file.writeframes(bytes(44100 * 2 * seconds))
    return out.getvalue()


class Fixture(BaseHTTPRequestHandler):
    audio = silence()
    preview = silence(2)
    download = b"m" * 8388608

    def do_GET(self):
        if self.path not in ("/first.wav", "/second.wav", "/track", "/preview.wav", "/invalid"):
            self.send_error(404)
            return
        media = self.path.endswith(".wav")
        body = self.audio if media else self.download
        if self.path == "/preview.wav":
            body = self.preview
        if self.path == "/invalid":
            body = b"<html>Unavailable</html>"
        total = len(body)
        span = self.headers.get("Range")
        start, end = 0, total - 1
        if span:
            first, last = span.removeprefix("bytes=").split("-")
            start = int(first)
            if last:
                end = min(end, int(last))
            if start > end:
                self.send_error(416)
                return
        self.send_response(206 if span else 200)
        if span:
            self.send_header("Content-Range", f"bytes {start}-{end}/{total}")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Type", "audio/wav" if media else "application/octet-stream")
        self.send_header("Content-Length", str(end + 1 - start))
        self.send_header("ETag", '"fixture"')
        self.send_header("Last-Modified", "Mon, 12 Jan 2026 18:00:00 GMT")
        self.end_headers()
        try:
            for pos in range(start, end + 1, 32768):
                self.wfile.write(body[pos:min(end + 1, pos + 32768)])
                if not media:
                    time.sleep(0.012)
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        port = str(server.server_port)
        env = dict(os.environ, MIYUVO_STREAM_PORT=port, MIYUVO_RANGE_PORT=port)
        result = subprocess.run(["swift", "test", "--filter",
                                 "DownloadFallbackTests|ReviewRegressionTests/test(BufferedStreamHandoff|TransferResume|OfflineAndFollow)"],
                                env=env)
        server.shutdown()
        raise SystemExit(result.returncode)
