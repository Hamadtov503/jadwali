"""خادم الاختبار: صفحة سريعة بصورة بطيئة (٣ ثوانٍ)، وصفحة تحوّل نفسها، ونموذج."""
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/img"):
            time.sleep(3)
        body = "<script>location.href='/slow?j'</script>" if self.path == "/jump" else \
            f"<title>{self.path}</title><p>ok</p><img src='/img?{self.path[-3:]}'>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        if self.path == "/login":
            self.send_header("Set-Cookie", "sid=v1; Path=/; HttpOnly; SameSite=Lax")
            self.send_header("Set-Cookie", "plain=v2; Path=/")
        self.end_headers()
        try:
            self.wfile.write(body.encode())
        except OSError:
            pass
    do_POST = do_GET
    def log_message(self, *a): pass

ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
