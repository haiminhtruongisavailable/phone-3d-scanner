# Fake IP Webcam /video (multipart MJPEG) for testing the grabber offline; serves a folder of JPEGs at FPS.
import sys, glob, time, socketserver, http.server
D, PORT, FPS = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
fs = [open(f, "rb").read() for f in sorted(glob.glob(D + "/*.jpg"))]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Type", "multipart/x-mixed-replace;boundary=Ba4oTvQMY8ew04N8dcnM"); self.end_headers()
        i = 0
        try:
            while True:
                b = fs[i % len(fs)]; self.wfile.write(b"--Ba4oTvQMY8ew04N8dcnM\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n" % len(b) + b + b"\r\n"); i += 1; time.sleep(1 / FPS)
        except (BrokenPipeError, ConnectionResetError): pass
    def log_message(self, *a): pass
socketserver.ThreadingTCPServer.allow_reuse_address = True
socketserver.ThreadingTCPServer(("0.0.0.0", PORT), H).serve_forever()