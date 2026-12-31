// baseline v0 Pi grabber: phone IP Webcam /video (MJPEG) -> keyframe select -> forward original JPEG to laptop.
// Stages timed per processed frame: receive, decode, sharpness, diff, select, forward.
// Decode: OpenCV (cv::imdecode, -DUSE_OPENCV) if available, else stb_image.h (header-only, no install).
// Receive thread keeps only the newest complete JPEG; the worker processes the newest (older ones counted as dropped).
#include <arpa/inet.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#include <algorithm>
#include <deque>
#ifdef USE_OPENCV
#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>
#else
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_JPEG
#include "stb_image.h"
#endif
constexpr int SW = 320, SH = 240;
#pragma pack(push, 1)
struct Hdr { uint32_t magic, idx; uint64_t t_us; uint32_t len; };
#pragma pack(pop)
static double now_ms() { return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
static int tcp_connect(const char* host, int port) {
  addrinfo hints{}, *r; hints.ai_socktype = SOCK_STREAM; char p[16]; snprintf(p, sizeof p, "%d", port);
  if (getaddrinfo(host, p, &hints, &r)) return -1;
  int s = socket(r->ai_family, SOCK_STREAM, 0); int one = 1; setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
  if (connect(s, r->ai_addr, r->ai_addrlen)) { close(s); s = -1; } freeaddrinfo(r); return s;
}
static bool send_all(int s, const void* p, size_t n) { auto* c = (const char*)p; while (n) { ssize_t k = send(s, c, n, MSG_NOSIGNAL); if (k <= 0) return false; c += k; n -= k; } return true; }
struct Frame { std::vector<uint8_t> jpg; double t_first, t_done; long seq; };
// gray 320x240 by box-averaging from a full-res gray image (stb path)
static void downscale(const uint8_t* g, int w, int h, std::vector<uint8_t>& o) {
  o.resize(SW * SH);
  for (int y = 0; y < SH; ++y) { int y0 = y * h / SH, y1 = std::max(y0 + 1, (y + 1) * h / SH);
    for (int x = 0; x < SW; ++x) { int x0 = x * w / SW, x1 = std::max(x0 + 1, (x + 1) * w / SW); unsigned s = 0;
      for (int yy = y0; yy < y1; ++yy) for (int xx = x0; xx < x1; ++xx) s += g[yy * w + xx];
      o[y * SW + x] = uint8_t(s / ((y1 - y0) * (x1 - x0))); } }
}
static double lap_var(const std::vector<uint8_t>& g) {
  double s = 0, s2 = 0; int n = 0;
  for (int y = 1; y < SH - 1; ++y) for (int x = 1; x < SW - 1; ++x) { int i = y * SW + x;
    int v = g[i - SW] + g[i + SW] + g[i - 1] + g[i + 1] - 4 * g[i]; s += v; s2 += double(v) * v; ++n; }
  double m = s / n; return s2 / n - m * m;
}
static double mad(const std::vector<uint8_t>& a, const std::vector<uint8_t>& b) {
  if (b.empty()) return 1e9; long s = 0; for (size_t i = 0; i < a.size(); ++i) s += std::abs(int(a[i]) - int(b[i])); return double(s) / a.size();
}
int main(int argc, char** argv) {
  if (argc < 10) { fprintf(stderr, "usage: %s <phone_host> <phone_port> <bind_addr e.g. 0.0.0.0> <listen_port> <csv> <max_keyframes> <max_seconds> <sharp_min> <diff_min> [max_kf_per_s=3]\n", argv[0]); return 1; }
  const char* ph = argv[1]; int pp = atoi(argv[2]); const char* lh = argv[3]; int lp = atoi(argv[4]);
  int maxkf = atoi(argv[6]); double maxs = atof(argv[7]), sharp_min = atof(argv[8]), diff_min = atof(argv[9]);
  double min_gap = 1000.0 / (argc > 10 ? atof(argv[10]) : 3.0);
  // Pi listens on <laptop_port>, the laptop's laptop_recv connects (same as the R1 replay; <laptop_host> is the bind address).
  int lsock = socket(AF_INET, SOCK_STREAM, 0), on = 1; setsockopt(lsock, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
  sockaddr_in a{}; a.sin_family = AF_INET; a.sin_port = htons(lp); inet_pton(AF_INET, lh, &a.sin_addr);
  if (bind(lsock, (sockaddr*)&a, sizeof a) || listen(lsock, 1)) { perror("bind/listen"); return 3; }
  printf("waiting for laptop_recv on port %d\n", lp); fflush(stdout);
  int ls = accept(lsock, nullptr, nullptr); setsockopt(ls, IPPROTO_TCP, TCP_NODELAY, &on, sizeof on); close(lsock);
  int ps = tcp_connect(ph, pp); if (ps < 0) { fprintf(stderr, "phone connect failed\n"); return 2; }
  std::string req = std::string("GET /video HTTP/1.1\r\nHost: ") + ph + "\r\nConnection: keep-alive\r\n\r\n"; send_all(ps, req.data(), req.size());
  std::mutex mu; std::condition_variable cv; Frame latest; bool have = false; std::atomic<bool> stop{false};
  std::atomic<long> received{0}, overwritten{0};
  std::thread rx([&] {  // split the multipart stream on JPEG SOI/EOI markers
    std::vector<uint8_t> buf(1 << 16), cur; bool in = false; double tf = 0; uint8_t prev = 0; long seq = 0;
    while (!stop) { ssize_t k = recv(ps, buf.data(), buf.size(), 0); if (k <= 0) break;
      for (ssize_t i = 0; i < k; ++i) { uint8_t c = buf[i];
        if (!in) { if (prev == 0xFF && c == 0xD8) { in = true; cur.assign({0xFF, 0xD8}); tf = now_ms(); } }
        else { cur.push_back(c); if (prev == 0xFF && c == 0xD9) { in = false; ++received;
          { std::lock_guard<std::mutex> l(mu); if (have) ++overwritten; latest = Frame{std::move(cur), tf, now_ms(), seq++}; have = true; } cv.notify_one(); cur.clear(); } }
        prev = c; } }
    stop = true; cv.notify_one();
  });
  FILE* csv = fopen(argv[5], "w");
  fprintf(csv, "seq,bytes,recv_ms,decode_ms,sharp_ms,diff_ms,select_ms,fwd_ms,lapvar,mad,kept,kf_idx,t_recv_done_ms,t_fwd_done_ms\n");
  std::vector<uint8_t> small, lastkf; double t0 = now_ms(), last_kf_t = -1e9; int nkf = 0; long processed = 0;
  while (!stop && nkf < maxkf && now_ms() - t0 < maxs * 1000) {
    Frame f; { std::unique_lock<std::mutex> l(mu); cv.wait_for(l, std::chrono::milliseconds(500), [&] { return have || stop.load(); }); if (!have) continue; f = std::move(latest); have = false; }
    double a0 = now_ms(); bool ok = true;
#ifdef USE_OPENCV
    cv::Mat g = cv::imdecode(cv::Mat(1, (int)f.jpg.size(), CV_8U, f.jpg.data()), cv::IMREAD_GRAYSCALE); ok = !g.empty();
    double a1 = now_ms(); cv::Mat s; if (ok) { cv::resize(g, s, cv::Size(SW, SH), 0, 0, cv::INTER_AREA); small.assign(s.data, s.data + SW * SH); }
#else
    int w, h, nc; uint8_t* g = stbi_load_from_memory(f.jpg.data(), (int)f.jpg.size(), &w, &h, &nc, 1); ok = g != nullptr;
    double a1 = now_ms(); if (ok) { downscale(g, w, h, small); stbi_image_free(g); }
#endif
    if (!ok) continue;
    double lv = lap_var(small); double a2 = now_ms();
    double d = mad(small, lastkf); double a3 = now_ms();
    // sharp_min < 0: adaptive, keep if lapvar >= |sharp_min| x median lapvar of the last 30 processed frames
    static std::deque<double> hist; hist.push_back(lv); if (hist.size() > 30) hist.pop_front();
    double thr = sharp_min; if (sharp_min < 0) { std::vector<double> v(hist.begin(), hist.end()); std::nth_element(v.begin(), v.begin() + v.size() / 2, v.end()); thr = -sharp_min * v[v.size() / 2]; }
    bool keep = lv >= thr && d >= diff_min && (a3 - last_kf_t) >= min_gap; double a4 = now_ms(), a5 = a4;
    if (keep) { Hdr hd{0x524E444Cu, (uint32_t)nkf, (uint64_t)(a4 * 1e3), (uint32_t)f.jpg.size()};
      if (!send_all(ls, &hd, sizeof hd) || !send_all(ls, f.jpg.data(), f.jpg.size())) { fprintf(stderr, "forward failed\n"); break; }
      a5 = now_ms(); lastkf = small; last_kf_t = a3; ++nkf; }
    ++processed;
    fprintf(csv, "%ld,%zu,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.1f,%.2f,%d,%d,%.3f,%.3f\n", f.seq, f.jpg.size(), f.t_done - f.t_first, a1 - a0, a2 - a1, a3 - a2, a4 - a3, a5 - a4, lv, d == 1e9 ? -1.0 : d, keep, keep ? nkf - 1 : -1, f.t_done - t0, a5 - t0);
    if (keep) { printf("\rkeyframes=%d processed=%ld received=%ld", nkf, processed, received.load()); fflush(stdout); }
  }
  stop = true; shutdown(ps, SHUT_RDWR); rx.join(); fclose(csv); close(ls); close(ps);
  double dt = (now_ms() - t0) / 1000;
  printf("\nGRAB_SUMMARY seconds=%.1f received=%ld processed=%ld keyframes=%d dropped_unprocessed=%ld rx_fps=%.2f proc_fps=%.2f kf_per_s=%.2f\n", dt, received.load(), processed, nkf, overwritten.load(), received / dt, processed / dt, nkf / dt);
  return 0;
}
