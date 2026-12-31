// R1 laptop receiver (Earth): connects to Pi, receives frames, logs fps / Mbps / gaps; optional save dir.
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <string>
#include <vector>
#pragma pack(push, 1)
struct Hdr { uint32_t magic, idx; uint64_t t_us; uint32_t len; };
#pragma pack(pop)
static double now_s() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
static bool recv_all(int s, void* p, size_t n) { auto* c = (char*)p; while (n) { ssize_t k = recv(s, c, n, 0); if (k <= 0) return false; c += k; n -= k; } return true; }
int main(int argc, char** argv) {
  if (argc < 3) { std::fprintf(stderr, "usage: %s <pi_ip> <port> [save_dir]\n", argv[0]); return 1; }
  int s = socket(AF_INET, SOCK_STREAM, 0); sockaddr_in a{}; a.sin_family = AF_INET; a.sin_port = htons(std::stoi(argv[2])); inet_pton(AF_INET, argv[1], &a.sin_addr);
  for (int i = 0; connect(s, (sockaddr*)&a, sizeof a); ++i) { if (i > 50) { perror("connect"); return 1; } usleep(200000); close(s); s = socket(AF_INET, SOCK_STREAM, 0); }
  std::vector<char> buf; Hdr h; uint32_t n = 0, expect = 0, gaps = 0; size_t bytes = 0; double t0 = 0, last = 0, maxgap = 0;
  while (recv_all(s, &h, sizeof h)) {
    if (h.magic != 0x524E444Cu) { std::printf("bad magic\n"); return 2; }
    buf.resize(h.len); if (!recv_all(s, buf.data(), h.len)) break;
    double t = now_s(); if (!n) t0 = t; else if (t - last > maxgap) maxgap = t - last; last = t;
    if (h.idx != expect) ++gaps; expect = h.idx + 1;
    if (argc > 3) { char p[512]; std::snprintf(p, sizeof p, "%s/%06u.jpg", argv[3], h.idx); std::ofstream(p, std::ios::binary).write(buf.data(), h.len); }
    ++n; bytes += h.len;
    if (n % 5 == 0) { double e = t - t0; std::printf("\rframes=%u fps=%.2f gaps=%u   ", n, n > 1 && e > 0 ? (n - 1) / e : 0.0, gaps); std::fflush(stdout); }
  }
  std::printf("\n");
  double dt = last - t0;
  std::printf("laptop_recv frames=%u seconds=%.3f fps=%.2f Mbps=%.2f idx_gaps=%u max_interframe_ms=%.1f\n", n, dt, n > 1 ? (n - 1) / dt : 0, bytes * 8 / dt / 1e6, gaps, maxgap * 1e3);
  return 0;
}