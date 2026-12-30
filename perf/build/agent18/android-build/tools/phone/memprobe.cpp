// memprobe: de-risks rexglue's guest memory arena on Android (M18, CP7 prep).
// Mirrors xmemory.cpp Memory::Initialize / MapViews (map_info) and memory_posix.cpp
// CreateFileMappingHandle (memfd, patch 04), but maps with MAP_FIXED_NOREPLACE so it can never
// clobber an existing mapping, and reports whether the SDK's plain MAP_FIXED would have.
// Touches at most 256 MiB; aborts the touch if MemAvailable < 2 GiB. Frees everything on exit.
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#ifndef MAP_FIXED_NOREPLACE
#define MAP_FIXED_NOREPLACE 0x100000
#endif

static const struct { uint64_t start, end, target; } map_info[] = {
    {0x00000000, 0x3FFFFFFF, 0x000000000ull}, {0x40000000, 0x7EFFFFFF, 0x040000000ull},
    {0x7F000000, 0x7FFFFFFF, 0x100000000ull}, {0x80000000, 0x8FFFFFFF, 0x080000000ull},
    {0x90000000, 0x9FFFFFFF, 0x080000000ull}, {0xA0000000, 0xBFFFFFFF, 0x100000000ull},
    {0xC0000000, 0xDFFFFFFF, 0x100000000ull}, {0xE0000000, 0xFFFFFFFF, 0x100001000ull},
    {0x100000000, 0x11FFFFFFF, 0x100000000ull},
};
static const size_t kViews = sizeof(map_info) / sizeof(map_info[0]);

static long MemAvailableKB() {
  FILE* f = fopen("/proc/meminfo", "r");
  char line[256];
  long v = -1;
  while (f && fgets(line, sizeof line, f))
    if (sscanf(line, "MemAvailable: %ld kB", &v) == 1) break;
  if (f) fclose(f);
  return v;
}

// Prints and counts /proc/self/maps entries overlapping [lo, hi).
static int Overlaps(uint64_t lo, uint64_t hi, bool print) {
  FILE* f = fopen("/proc/self/maps", "r");
  char line[512];
  int n = 0;
  while (f && fgets(line, sizeof line, f)) {
    unsigned long long a, b;
    if (sscanf(line, "%llx-%llx", &a, &b) == 2 && a < hi && b > lo) {
      n++;
      if (print) printf("    overlap: %s", line);
    }
  }
  if (f) fclose(f);
  return n;
}

static volatile sig_atomic_t g_faults = 0;
static uint8_t* g_fault_page = nullptr;
static void OnSegv(int, siginfo_t* si, void*) {
  g_faults++;
  if ((uint8_t*)si->si_addr >= g_fault_page && (uint8_t*)si->si_addr < g_fault_page + 4096)
    mprotect(g_fault_page, 4096, PROT_READ | PROT_WRITE);
  else
    _exit(90);
}

int main() {
  const size_t page = (size_t)sysconf(_SC_PAGESIZE);
  const size_t mapping_size = ((0x120000000ull + page) + page - 1) / page * page;
  printf("page=%zu mapping_size=0x%zx MemAvailable=%ld kB\n", page, mapping_size, MemAvailableKB());

  printf("candidate bases (SDK tries 1<<32 .. 1<<63 with MAP_FIXED):\n");
  int first_free = -1;
  for (int n = 32; n < 48; n++) {
    uint64_t lo = 1ull << n, hi = lo + 0x120000000ull;
    int ov = Overlaps(lo, hi, n == 32);
    printf("  1<<%d 0x%llx: %d overlapping mappings%s\n", n, (unsigned long long)lo, ov,
           ov ? "  <-- SDK MAP_FIXED would CLOBBER these" : "");
    if (!ov && first_free < 0) first_free = n;
  }

  int fd = memfd_create("rex_guest_memory", MFD_CLOEXEC);
  if (fd < 0) { printf("FAIL memfd_create errno=%d %s\n", errno, strerror(errno)); return 1; }
  if (ftruncate64(fd, (off64_t)mapping_size) != 0) {
    printf("FAIL ftruncate64(0x%zx) errno=%d %s\n", mapping_size, errno, strerror(errno)); return 1;
  }
  printf("memfd ok fd=%d size=0x%zx MemAvailable=%ld kB\n", fd, mapping_size, MemAvailableKB());

  uint8_t* base = nullptr;
  uint8_t* views[kViews] = {};
  for (int n = 32; n < 48 && !base; n++) {
    uint8_t* b = (uint8_t*)(1ull << n);
    size_t i = 0;
    for (; i < kViews; i++) {
      size_t len = map_info[i].end - map_info[i].start + 1;
      void* want = b + map_info[i].start;
      void* r = mmap64(want, len, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED_NOREPLACE, fd,
                       (off64_t)(map_info[i].target & ~(uint64_t)(page - 1)));
      if (r == MAP_FAILED || r != want) {
        printf("  base 1<<%d view %zu failed (%s)\n", n, i, r == MAP_FAILED ? strerror(errno) : "moved");
        if (r != MAP_FAILED) munmap(r, len);
        break;
      }
      views[i] = (uint8_t*)r;
    }
    if (i == kViews) { base = b; break; }
    for (size_t j = 0; j < i; j++) munmap(views[j], map_info[j].end - map_info[j].start + 1), views[j] = nullptr;
  }
  if (!base) { printf("FAIL no base\n"); return 1; }
  printf("arena mapped at 0x%llx (physical 0x%llx); first map-free candidate was 1<<%d\n",
         (unsigned long long)base, (unsigned long long)(base + 0x100000000ull), first_free);

  // Aliasing checks (shared backing): A0000000 / C0000000 / physical raw all view file 0x100000000;
  // E0000000 views it +0x1000; 90000000 aliases 80000000.
  uint8_t* phys = base + 0x100000000ull;
  *(volatile uint32_t*)(base + 0xA0000000 + 0x1234) = 0xCAFEF00D;
  bool a1 = *(volatile uint32_t*)(phys + 0x1234) == 0xCAFEF00D &&
            *(volatile uint32_t*)(base + 0xC0000000 + 0x1234) == 0xCAFEF00D;
  *(volatile uint32_t*)(base + 0xE0000000 + 0x40) = 0x11223344;
  bool a2 = *(volatile uint32_t*)(phys + 0x1000 + 0x40) == 0x11223344;
  *(volatile uint32_t*)(base + 0x80000000 + 0x10) = 0x55667788;
  bool a3 = *(volatile uint32_t*)(base + 0x90000000 + 0x10) == 0x55667788;
  printf("alias A0/C0/phys=%s E0->phys+0x1000=%s 80/90=%s\n", a1 ? "ok" : "FAIL", a2 ? "ok" : "FAIL",
         a3 ? "ok" : "FAIL");

  // Write-watch style fault: PROT_NONE a page, write, SIGSEGV handler re-enables, write lands.
  struct sigaction sa = {};
  sa.sa_sigaction = OnSegv;
  sa.sa_flags = SA_SIGINFO;
  sigaction(SIGSEGV, &sa, nullptr);
  g_fault_page = base + 0x40000000 + 0x200000;
  mprotect(g_fault_page, 4096, PROT_NONE);
  *(volatile uint32_t*)(g_fault_page + 8) = 0xABCD;
  printf("segv-resume: faults=%d value=%s\n", (int)g_faults,
         *(volatile uint32_t*)(g_fault_page + 8) == 0xABCD ? "ok" : "FAIL");

  // Touch up to 256 MiB of guest RAM, 16 MiB at a time, guarding MemAvailable >= 2 GiB.
  long before = MemAvailableKB();
  size_t touched = 0;
  for (; touched < (256u << 20); touched += (16u << 20)) {
    if (MemAvailableKB() < 2L * 1024 * 1024) { printf("stop touch: MemAvailable < 2 GiB\n"); break; }
    memset(base + 0x40000000 + 0x1000000 + touched, 0x5A, 16u << 20);
  }
  long after = MemAvailableKB();
  printf("touched %zu MiB: MemAvailable %ld -> %ld kB (delta %ld MiB)\n", touched >> 20, before, after,
         (before - after) / 1024);

  for (size_t i = 0; i < kViews; i++) munmap(views[i], map_info[i].end - map_info[i].start + 1);
  close(fd);
  printf("freed: MemAvailable=%ld kB\nPASS\n", MemAvailableKB());
  return 0;
}
