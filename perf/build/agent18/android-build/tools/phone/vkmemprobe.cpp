// vkmemprobe: Adreno (KGSL) Vulkan memory behaviour + zero-copy feasibility for the guest's
// 512 MiB shared-memory buffer (M18). No surface, no swapchain. Run from /data/local/tmp/lego/test.
// Safety: every allocation is guarded so MemAvailable stays >= 2 GiB (+margin); everything is freed.
#define VK_USE_PLATFORM_ANDROID_KHR 1
#include <android/hardware_buffer.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vulkan/vulkan.h>

#include <string>
#include <algorithm>
#include <time.h>
#include <vector>

static const VkDeviceSize MiB = 1ull << 20, GiB = 1ull << 30;
static const long kFloorKB = 2L * 1024 * 1024;  // 2 GiB MemAvailable floor

static long MemAvailKB() {
  FILE* f = fopen("/proc/meminfo", "r");
  char l[256];
  long v = -1;
  while (f && fgets(l, sizeof l, f))
    if (sscanf(l, "MemAvailable: %ld kB", &v) == 1) break;
  if (f) fclose(f);
  return v;
}
static long Rollup(const char* key) {
  FILE* f = fopen("/proc/self/smaps_rollup", "r");
  char l[256];
  long v = -1;
  size_t kl = strlen(key);
  while (f && fgets(l, sizeof l, f))
    if (!strncmp(l, key, kl) && l[kl] == ':') { v = atol(l + kl + 1); break; }
  if (f) fclose(f);
  return v;
}
static long g_base_avail = 0;
static void Snap(const char* label, bool dumpsys = true) {
  long a = MemAvailKB();
  printf("  [%-34s] MemAvail=%7ld MiB (d=%+6ld) Rss=%6ld Pss=%6ld PssAnon=%6ld PssFile=%6ld PssShmem=%6ld MiB",
         label, a / 1024, (a - g_base_avail) / 1024, Rollup("Rss") / 1024, Rollup("Pss") / 1024,
         Rollup("Pss_Anon") / 1024, Rollup("Pss_File") / 1024, Rollup("Pss_Shmem") / 1024);
  if (dumpsys) {
    char cmd[96];
    snprintf(cmd, sizeof cmd, "dumpsys meminfo %d 2>/dev/null", getpid());
    FILE* p = popen(cmd, "r");
    char l[256];
    std::string extra;
    while (p && fgets(l, sizeof l, p)) {
      if (strstr(l, "mtrack") || strstr(l, "Graphics:") || strstr(l, "Gfx dev") || strstr(l, "TOTAL PSS")) {
        std::string s(l);
        while (!s.empty() && (s.back() == '\n' || s.back() == '\r')) s.pop_back();
        size_t b = s.find_first_not_of(' ');
        extra += " | " + s.substr(b == std::string::npos ? 0 : b);
      }
    }
    if (p) pclose(p);
    printf("%s", extra.c_str());
  }
  printf("\n");
  fflush(stdout);
}
static bool Room(VkDeviceSize bytes, const char* what) {
  long a = MemAvailKB();
  if (a - (long)(bytes / 1024) < kFloorKB + 256 * 1024) {
    printf("  SKIP %s: MemAvailable %ld MiB too low for %llu MiB (floor 2 GiB + 256 MiB margin)\n", what,
           a / 1024, (unsigned long long)(bytes / MiB));
    return false;
  }
  return true;
}
#define VKCHK(x)                                                         \
  ([&]() {                                                               \
    VkResult r_ = (x);                                                   \
    if (r_ != VK_SUCCESS) printf("  %s -> VkResult %d\n", #x, (int)r_); \
    return r_;                                                           \
  }())

static std::string MemFlags(VkMemoryPropertyFlags f) {
  std::string s;
  if (f & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT) s += "DEVICE_LOCAL|";
  if (f & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) s += "HOST_VISIBLE|";
  if (f & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) s += "HOST_COHERENT|";
  if (f & VK_MEMORY_PROPERTY_HOST_CACHED_BIT) s += "HOST_CACHED|";
  if (f & VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT) s += "LAZILY_ALLOCATED|";
  if (f & VK_MEMORY_PROPERTY_PROTECTED_BIT) s += "PROTECTED|";
  if (s.empty()) s = "0|";
  s.pop_back();
  return s;
}

struct Ctx {
  VkInstance inst = VK_NULL_HANDLE;
  VkPhysicalDevice pd = VK_NULL_HANDLE;
  VkDevice dev = VK_NULL_HANDLE;
  VkQueue q = VK_NULL_HANDLE;
  uint32_t qf = 0;
  VkCommandPool pool = VK_NULL_HANDLE;
  VkPhysicalDeviceMemoryProperties mp{};
  VkPhysicalDeviceProperties props{};
  std::vector<std::string> exts;
  bool Has(const char* e) const {
    for (auto& x : exts) if (x == e) return true;
    return false;
  }
  // small host-visible readback buffer
  VkBuffer rb = VK_NULL_HANDLE;
  VkDeviceMemory rbm = VK_NULL_HANDLE;
  uint32_t* rbp = nullptr;
} C;

static int FindType(uint32_t bits, VkMemoryPropertyFlags want) {
  for (uint32_t i = 0; i < C.mp.memoryTypeCount; i++)
    if ((bits & (1u << i)) && (C.mp.memoryTypes[i].propertyFlags & want) == want) return (int)i;
  return -1;
}

static const VkBufferUsageFlags kUsage =
    VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;

static VkBuffer MakeBuffer(VkDeviceSize size, VkExternalMemoryHandleTypeFlags ext, VkMemoryRequirements* req) {
  VkExternalMemoryBufferCreateInfo e{VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO};
  e.handleTypes = ext;
  VkBufferCreateInfo bi{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
  bi.pNext = ext ? &e : nullptr;
  bi.size = size;
  bi.usage = kUsage;
  bi.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
  VkBuffer b = VK_NULL_HANDLE;
  if (VKCHK(vkCreateBuffer(C.dev, &bi, nullptr, &b)) != VK_SUCCESS) return VK_NULL_HANDLE;
  vkGetBufferMemoryRequirements(C.dev, b, req);
  return b;
}

// GPU: copy 4 KiB at src+0 -> readback, fill 4 KiB at src+8192 with 0xA5A5A5A5, then host barrier.
static bool GpuRoundTrip(VkBuffer buf) {
  VkCommandBufferAllocateInfo ai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
  ai.commandPool = C.pool;
  ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
  ai.commandBufferCount = 1;
  VkCommandBuffer cb;
  if (VKCHK(vkAllocateCommandBuffers(C.dev, &ai, &cb))) return false;
  VkCommandBufferBeginInfo bi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
  bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
  vkBeginCommandBuffer(cb, &bi);
  VkBufferCopy cp{0, 0, 4096};
  vkCmdCopyBuffer(cb, buf, C.rb, 1, &cp);
  vkCmdFillBuffer(cb, buf, 8192, 4096, 0xA5A5A5A5u);
  VkMemoryBarrier mb{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
  mb.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
  mb.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
  vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &mb, 0, nullptr, 0,
                       nullptr);
  vkEndCommandBuffer(cb);
  VkFenceCreateInfo fi{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
  VkFence f;
  vkCreateFence(C.dev, &fi, nullptr, &f);
  VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
  si.commandBufferCount = 1;
  si.pCommandBuffers = &cb;
  bool ok = VKCHK(vkQueueSubmit(C.q, 1, &si, f)) == VK_SUCCESS &&
            VKCHK(vkWaitForFences(C.dev, 1, &f, VK_TRUE, 10ull * 1000 * 1000 * 1000)) == VK_SUCCESS;
  vkDestroyFence(C.dev, f, nullptr);
  vkFreeCommandBuffers(C.dev, C.pool, 1, &cb);
  return ok;
}
// GPU fill of [off, off+size) (used to see whether GPU-side first touch commits pages).
static bool GpuFill(VkBuffer buf, VkDeviceSize off, VkDeviceSize size) {
  VkCommandBufferAllocateInfo ai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
  ai.commandPool = C.pool;
  ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
  ai.commandBufferCount = 1;
  VkCommandBuffer cb;
  if (VKCHK(vkAllocateCommandBuffers(C.dev, &ai, &cb))) return false;
  VkCommandBufferBeginInfo bi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
  vkBeginCommandBuffer(cb, &bi);
  vkCmdFillBuffer(cb, buf, off, size, 0x3C3C3C3Cu);
  vkEndCommandBuffer(cb);
  VkFenceCreateInfo fi{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
  VkFence f;
  vkCreateFence(C.dev, &fi, nullptr, &f);
  VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
  si.commandBufferCount = 1;
  si.pCommandBuffers = &cb;
  bool ok = VKCHK(vkQueueSubmit(C.q, 1, &si, f)) == VK_SUCCESS &&
            VKCHK(vkWaitForFences(C.dev, 1, &f, VK_TRUE, 10ull * 1000 * 1000 * 1000)) == VK_SUCCESS;
  vkDestroyFence(C.dev, f, nullptr);
  vkFreeCommandBuffers(C.dev, C.pool, 1, &cb);
  return ok;
}
// CPU writes pattern at cpu[0..4K); GPU copies it back and fills cpu[8K..12K). Checks both.
static void CoherencyCheck(VkBuffer buf, volatile uint32_t* cpu, const char* tag) {
  for (int i = 0; i < 1024; i++) cpu[i] = 0x12340000u + i;
  memset(C.rbp, 0, 4096);
  bool sub = GpuRoundTrip(buf);
  bool r1 = true, r2 = true;
  for (int i = 0; i < 1024; i++) r1 &= C.rbp[i] == 0x12340000u + i;
  for (int i = 0; i < 1024; i++) r2 &= cpu[2048 + i] == 0xA5A5A5A5u;
  printf("  coherency %-28s submit=%s CPU->GPU=%s GPU->CPU=%s\n", tag, sub ? "ok" : "FAIL", r1 ? "ok" : "FAIL",
         r2 ? "ok" : "FAIL");
}

static void* MapAligned(int fd, size_t len, off64_t off, size_t align) {
  size_t span = len + align;
  uint8_t* r = (uint8_t*)mmap(nullptr, span, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (r == MAP_FAILED) return nullptr;
  uint8_t* a = (uint8_t*)(((uintptr_t)r + align - 1) & ~(uintptr_t)(align - 1));
  void* m = fd >= 0 ? mmap64(a, len, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, fd, off)
                    : mmap(a, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
  if (m == MAP_FAILED) { munmap(r, span); return nullptr; }
  if (a > r) munmap(r, a - r);
  if (r + span > a + len) munmap(a + len, (r + span) - (a + len));
  return a;
}

// ---------------------------------------------------------------------------------------------
static void Test2_AllocPerType() {
  printf("\n== 2. 512 MiB buffer per memory type: commit behaviour ==\n");
  VkMemoryRequirements req;
  VkBuffer probe = MakeBuffer(512 * MiB, 0, &req);
  if (!probe) return;
  printf("  512 MiB storage buffer: size=%llu align=%llu memoryTypeBits=0x%x\n", (unsigned long long)req.size,
         (unsigned long long)req.alignment, req.memoryTypeBits);
  vkDestroyBuffer(C.dev, probe, nullptr);
  std::vector<VkMemoryPropertyFlags> seen;
  for (uint32_t t = 0; t < C.mp.memoryTypeCount; t++) {
    VkMemoryPropertyFlags fl = C.mp.memoryTypes[t].propertyFlags;
    if (!(req.memoryTypeBits & (1u << t))) continue;
    bool dup = false;
    for (auto s : seen) dup |= s == fl;
    if (dup || (fl & VK_MEMORY_PROPERTY_PROTECTED_BIT)) continue;
    seen.push_back(fl);
    printf(" type %u [%s] heap %u\n", t, MemFlags(fl).c_str(), C.mp.memoryTypes[t].heapIndex);
    if (!Room(512 * MiB + 128 * MiB, "alloc")) continue;
    g_base_avail = MemAvailKB();
    VkBuffer b = MakeBuffer(512 * MiB, 0, &req);
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = t;
    VkDeviceMemory m;
    Snap("before alloc");
    if (VKCHK(vkAllocateMemory(C.dev, &ai, nullptr, &m))) { vkDestroyBuffer(C.dev, b, nullptr); continue; }
    Snap("after vkAllocateMemory");
    VKCHK(vkBindBufferMemory(C.dev, b, m, 0));
    Snap("after bind");
    if (MemAvailKB() < kFloorKB) { printf("  floor hit, freeing\n"); }
    else if (fl & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) {
      void* p = nullptr;
      if (!VKCHK(vkMapMemory(C.dev, m, 0, VK_WHOLE_SIZE, 0, &p))) {
        Snap("after vkMapMemory");
        if (Room(128 * MiB, "cpu touch")) {
          memset(p, 0x5A, 128 * MiB);
          Snap("after CPU touch 128 MiB");
        }
        if (Room(128 * MiB, "gpu fill")) {
          GpuFill(b, 256 * MiB, 128 * MiB);
          Snap("after GPU fill next 128 MiB");
        }
        CoherencyCheck(b, (volatile uint32_t*)p, "(native alloc)");
        vkUnmapMemory(C.dev, m);
      }
    } else if (Room(128 * MiB, "gpu fill")) {
      GpuFill(b, 0, 128 * MiB);
      Snap("after GPU fill 128 MiB");
    }
    vkDestroyBuffer(C.dev, b, nullptr);
    vkFreeMemory(C.dev, m, nullptr);
    Snap("after free");
  }

  printf("\n== 2b. larger single allocations (alloc+bind only, no touch) ==\n");
  int t = FindType(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT | VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                           VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
  if (t < 0) t = FindType(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
  for (VkDeviceSize sz : {1 * GiB, 2 * GiB, 3 * GiB, 4 * GiB}) {
    g_base_avail = MemAvailKB();
    VkBuffer b = MakeBuffer(sz, 0, &req);
    if (!b) { printf("  %llu MiB: vkCreateBuffer failed\n", (unsigned long long)(sz / MiB)); break; }
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = (uint32_t)t;
    VkDeviceMemory m;
    VkResult r = vkAllocateMemory(C.dev, &ai, nullptr, &m);
    long d = (MemAvailKB() - g_base_avail) / 1024;
    printf("  %4llu MiB type %d: vkAllocateMemory=%d, MemAvail delta %+ld MiB\n", (unsigned long long)(sz / MiB), t,
           (int)r, d);
    if (r == VK_SUCCESS) {
      VkResult rb = vkBindBufferMemory(C.dev, b, m, 0);
      printf("         bind=%d\n", (int)rb);
      Snap("  large alloc bound", false);
      vkFreeMemory(C.dev, m, nullptr);
    }
    vkDestroyBuffer(C.dev, b, nullptr);
    if (r != VK_SUCCESS || d < -256 || MemAvailKB() < kFloorKB + 1024 * 1024) {
      printf("  stopping large-alloc ladder (failed, eager commit or memory low)\n");
      break;
    }
  }
}

// ---------------------------------------------------------------------------------------------
static void Test3a_HostImport() {
  printf("\n== 3a. VK_EXT_external_memory_host ==\n");
  if (!C.Has(VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME)) { printf("  NOT supported\n"); return; }
  VkPhysicalDeviceExternalMemoryHostPropertiesEXT hp{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTERNAL_MEMORY_HOST_PROPERTIES_EXT};
  VkPhysicalDeviceProperties2 p2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2};
  p2.pNext = &hp;
  vkGetPhysicalDeviceProperties2(C.pd, &p2);
  size_t align = (size_t)hp.minImportedHostPointerAlignment;
  printf("  minImportedHostPointerAlignment=%zu\n", align);
  auto getHPP = (PFN_vkGetMemoryHostPointerPropertiesEXT)vkGetDeviceProcAddr(C.dev, "vkGetMemoryHostPointerPropertiesEXT");

  // Guest-style backing: memfd of the full arena size, view at the guest-physical offset.
  int fd = memfd_create("rex_guest_memory", MFD_CLOEXEC);
  const off64_t kArena = 0x120001000ll;
  if (fd < 0 || ftruncate64(fd, kArena) != 0) { printf("  memfd failed errno=%d\n", errno); return; }

  struct Src { const char* name; int fd; off64_t off; };
  Src srcs[] = {{"memfd view @0x100000000 (guest phys)", fd, 0x100000000ll}, {"anonymous mmap", -1, 0}};
  for (auto& s : srcs) {
    for (VkExternalMemoryHandleTypeFlagBits ht :
         {VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT,
          VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_MAPPED_FOREIGN_MEMORY_BIT_EXT}) {
      const char* hn = ht == VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT ? "HOST_ALLOCATION" : "HOST_MAPPED_FOREIGN";
      const VkDeviceSize sz = 512 * MiB;
      if (!Room(sz, "host import")) continue;
      g_base_avail = MemAvailKB();
      void* p = MapAligned(s.fd, sz, s.off, align < 4096 ? 4096 : align);
      if (!p) { printf("  %s: mmap failed\n", s.name); continue; }
      VkMemoryHostPointerPropertiesEXT hpp{VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT};
      VkResult r = getHPP(C.dev, ht, p, &hpp);
      printf(" %s / %s: vkGetMemoryHostPointerProperties=%d memoryTypeBits=0x%x\n", s.name, hn, (int)r,
             hpp.memoryTypeBits);
      if (r == VK_SUCCESS && hpp.memoryTypeBits) {
        VkMemoryRequirements req;
        VkBuffer b = MakeBuffer(sz, ht, &req);
        uint32_t bits = req.memoryTypeBits & hpp.memoryTypeBits;
        int t = FindType(bits, 0);
        printf("   buffer reqs size=%llu align=%llu bits=0x%x -> type %d [%s]\n", (unsigned long long)req.size,
               (unsigned long long)req.alignment, req.memoryTypeBits, t,
               t >= 0 ? MemFlags(C.mp.memoryTypes[t].propertyFlags).c_str() : "-");
        if (b && t >= 0) {
          VkImportMemoryHostPointerInfoEXT imp{VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT};
          imp.handleType = ht;
          imp.pHostPointer = p;
          VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
          ai.pNext = &imp;
          ai.allocationSize = sz;
          ai.memoryTypeIndex = (uint32_t)t;
          VkDeviceMemory m;
          Snap("   before import", false);
          if (!VKCHK(vkAllocateMemory(C.dev, &ai, nullptr, &m))) {
            Snap("   after import (vkAllocateMemory)");
            if (!VKCHK(vkBindBufferMemory(C.dev, b, m, 0))) {
              CoherencyCheck(b, (volatile uint32_t*)p, "(imported host ptr)");
              if (Room(128 * MiB, "touch")) {
                memset((uint8_t*)p + 64 * MiB, 0x77, 128 * MiB);
                Snap("   after CPU touch 128 MiB");
              }
            }
            vkFreeMemory(C.dev, m, nullptr);
          }
        }
        if (b) vkDestroyBuffer(C.dev, b, nullptr);
      }
      munmap(p, sz);
      if (s.fd >= 0) fallocate(s.fd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, 0, kArena);
      Snap("   after free+punch", false);
    }
  }

  printf(" max import size ladder (memfd offset 0, HOST_ALLOCATION):\n");
  for (VkDeviceSize sz : {1 * GiB, 2 * GiB, 4 * GiB, (VkDeviceSize)0x120000000ull}) {
    if (!Room(sz / 4, "import ladder")) break;  // imports seen lazy above are guarded again below
    g_base_avail = MemAvailKB();
    void* p = MapAligned(fd, sz, 0, align < 4096 ? 4096 : align);
    if (!p) { printf("  %llu MiB: mmap failed\n", (unsigned long long)(sz / MiB)); break; }
    VkMemoryHostPointerPropertiesEXT hpp{VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT};
    getHPP(C.dev, VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT, p, &hpp);
    VkMemoryRequirements req;
    VkBuffer b = MakeBuffer(sz, VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT, &req);
    int t = FindType(req.memoryTypeBits & hpp.memoryTypeBits, 0);
    VkResult r = VK_ERROR_UNKNOWN;
    long d = 0;
    if (b && t >= 0) {
      VkImportMemoryHostPointerInfoEXT imp{VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT};
      imp.handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT;
      imp.pHostPointer = p;
      VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
      ai.pNext = &imp;
      ai.allocationSize = sz;
      ai.memoryTypeIndex = (uint32_t)t;
      VkDeviceMemory m;
      r = vkAllocateMemory(C.dev, &ai, nullptr, &m);
      d = (MemAvailKB() - g_base_avail) / 1024;
      if (r == VK_SUCCESS) {
        VkResult rb = vkBindBufferMemory(C.dev, b, m, 0);
        printf("  %5llu MiB: import ok, bind=%d, MemAvail delta %+ld MiB\n", (unsigned long long)(sz / MiB), (int)rb, d);
        vkFreeMemory(C.dev, m, nullptr);
      }
    }
    if (r != VK_SUCCESS)
      printf("  %5llu MiB: import FAILED VkResult %d (type %d, bits 0x%x)\n", (unsigned long long)(sz / MiB), (int)r, t,
             hpp.memoryTypeBits);
    if (b) vkDestroyBuffer(C.dev, b, nullptr);
    munmap(p, sz);
    fallocate(fd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, 0, kArena);
    if (r != VK_SUCCESS || d < -256) break;  // failed, or import pins pages: don't go bigger
  }
  close(fd);
  Snap("  host-import tests done", false);
}

// ---------------------------------------------------------------------------------------------
typedef struct { int version, numFds, numInts, data[0]; } NativeHandle;

// Run in its own process per variant (driven by run_vkmemprobe.sh): the QTI gralloc mapper aborts
// inside AHardwareBuffer_isSupported for some descriptors (see out\phone-vkmemprobe.txt, first run).
static void Test3b_AHB(VkDeviceSize szArg, int variant, bool querySupported) {
  printf("\n== 3b. VK_ANDROID_external_memory_android_hardware_buffer (BLOB) ==\n");
  if (!C.Has(VK_ANDROID_EXTERNAL_MEMORY_ANDROID_HARDWARE_BUFFER_EXTENSION_NAME)) { printf("  NOT supported\n"); return; }
  auto getAHBProps = (PFN_vkGetAndroidHardwareBufferPropertiesANDROID)vkGetDeviceProcAddr(
      C.dev, "vkGetAndroidHardwareBufferPropertiesANDROID");
  void* nw = dlopen("libnativewindow.so", RTLD_NOW);
  auto getNH = nw ? (const NativeHandle* (*)(const AHardwareBuffer*))dlsym(nw, "AHardwareBuffer_getNativeHandle") : nullptr;
  const uint64_t kCpuOften = AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN | AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN;
  const uint64_t kCpuRarely = AHARDWAREBUFFER_USAGE_CPU_READ_RARELY | AHARDWAREBUFFER_USAGE_CPU_WRITE_RARELY;
  const uint64_t usages[] = {AHARDWAREBUFFER_USAGE_GPU_DATA_BUFFER | kCpuOften,   // 0
                             AHARDWAREBUFFER_USAGE_GPU_DATA_BUFFER | kCpuRarely,  // 1
                             AHARDWAREBUFFER_USAGE_GPU_DATA_BUFFER,               // 2
                             kCpuOften,                                           // 3
                             AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE | kCpuOften};  // 4
  const uint64_t usage = usages[variant < 0 || variant > 4 ? 0 : variant];
  for (VkDeviceSize sz : {szArg}) {
    printf(" BLOB %llu MiB, usage variant %d = 0x%llx, isSupported query %s:\n", (unsigned long long)(sz / MiB), variant,
           (unsigned long long)usage, querySupported ? "on" : "off");
    if (!Room(sz, "AHB alloc")) break;
    g_base_avail = MemAvailKB();
    AHardwareBuffer_Desc d{};
    d.width = (uint32_t)sz;
    d.height = 1;
    d.layers = 1;
    d.format = AHARDWAREBUFFER_FORMAT_BLOB;
    d.usage = usage;
    if (querySupported) printf("  AHardwareBuffer_isSupported=%d\n", AHardwareBuffer_isSupported(&d));
    AHardwareBuffer* ahb = nullptr;
    int ar = AHardwareBuffer_allocate(&d, &ahb);
    if (ar != 0) { printf("  AHardwareBuffer_allocate failed %d\n", ar); break; }
    Snap("  after AHardwareBuffer_allocate");
    VkAndroidHardwareBufferPropertiesANDROID pr{VK_STRUCTURE_TYPE_ANDROID_HARDWARE_BUFFER_PROPERTIES_ANDROID};
    VKCHK(getAHBProps(C.dev, ahb, &pr));
    printf("  AHB props: allocationSize=%llu memoryTypeBits=0x%x\n", (unsigned long long)pr.allocationSize,
           pr.memoryTypeBits);
    VkMemoryRequirements req;
    VkBuffer b = MakeBuffer(sz, VK_EXTERNAL_MEMORY_HANDLE_TYPE_ANDROID_HARDWARE_BUFFER_BIT_ANDROID, &req);
    int t = b ? FindType(req.memoryTypeBits & pr.memoryTypeBits, 0) : -1;
    printf("  storage buffer bits=0x%x -> type %d [%s]\n", b ? req.memoryTypeBits : 0, t,
           t >= 0 ? MemFlags(C.mp.memoryTypes[t].propertyFlags).c_str() : "-");
    VkDeviceMemory m = VK_NULL_HANDLE;
    bool bound = false;
    if (t >= 0) {
      VkImportAndroidHardwareBufferInfoANDROID imp{VK_STRUCTURE_TYPE_IMPORT_ANDROID_HARDWARE_BUFFER_INFO_ANDROID};
      imp.buffer = ahb;
      VkMemoryDedicatedAllocateInfo ded{VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO};
      ded.buffer = b;
      imp.pNext = &ded;
      VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
      ai.pNext = &imp;
      ai.allocationSize = pr.allocationSize;
      ai.memoryTypeIndex = (uint32_t)t;
      if (!VKCHK(vkAllocateMemory(C.dev, &ai, nullptr, &m))) {
        Snap("  after Vulkan import");
        bound = !VKCHK(vkBindBufferMemory(C.dev, b, m, 0));
      }
    }
    void* cpu = nullptr;
    int lr = AHardwareBuffer_lock(ahb, AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN | AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, -1,
                                  nullptr, &cpu);
    printf("  AHardwareBuffer_lock=%d ptr=%p\n", lr, cpu);
    if (lr == 0 && cpu) {
      if (sz >= 256 * MiB && Room(128 * MiB, "touch")) {
        memset((uint8_t*)cpu + 64 * MiB, 0x66, 128 * MiB);
        Snap("  after CPU touch 128 MiB (locked)");
      }
      if (bound) CoherencyCheck(b, (volatile uint32_t*)cpu, "(AHB, CPU-locked)");
      // dma-buf fd: can it be mmapped by us at arbitrary (guest) addresses and with offsets?
      const NativeHandle* nh = getNH ? getNH(ahb) : nullptr;
      if (nh && nh->numFds > 0 && sz >= 128 * MiB) {
        int dfd = nh->data[0];
        uint8_t* v1 = (uint8_t*)MapAligned(dfd, 16 * MiB, 0, 1 * MiB);
        uint8_t* v2 = (uint8_t*)MapAligned(dfd, 16 * MiB, 0, 1 * MiB);
        uint8_t* v3 = (uint8_t*)MapAligned(dfd, 16 * MiB, 64 * MiB, 1 * MiB);
        printf("  dma-buf fd=%d numFds=%d numInts=%d: mmap@0 v1=%p v2=%p, mmap@64MiB v3=%p (errno %d)\n", dfd,
               nh->numFds, nh->numInts, v1, v2, v3, errno);
        if (v1 && v2) {
          *(volatile uint32_t*)(v1 + 0x100) = 0xBEEF0001;
          bool al = *(volatile uint32_t*)(v2 + 0x100) == 0xBEEF0001 &&
                    *(volatile uint32_t*)((uint8_t*)cpu + 0x100) == 0xBEEF0001;
          printf("  dma-buf alias (v1 -> v2 and -> lock ptr): %s\n", al ? "ok" : "FAIL");
        }
        if (v3) {
          *(volatile uint32_t*)(v3 + 0x40) = 0xBEEF0002;
          printf("  dma-buf offset view (v3 -> lock ptr+64MiB): %s\n",
                 *(volatile uint32_t*)((uint8_t*)cpu + 64 * MiB + 0x40) == 0xBEEF0002 ? "ok" : "FAIL");
        }
        if (v1) munmap(v1, 16 * MiB);
        if (v2) munmap(v2, 16 * MiB);
        if (v3) munmap(v3, 16 * MiB);
      } else if (sz >= 128 * MiB) {
        printf("  AHardwareBuffer_getNativeHandle unavailable (dlsym %s)\n", getNH ? "ok" : "failed");
      }
      AHardwareBuffer_unlock(ahb, nullptr);
    }
    if (m) vkFreeMemory(C.dev, m, nullptr);
    if (b) vkDestroyBuffer(C.dev, b, nullptr);
    AHardwareBuffer_release(ahb);
    Snap("  after release");
  }
}

// ---------------------------------------------------------------------------------------------
static uint8_t* volatile g_ww_page = nullptr;
static volatile int g_ww_hits = 0;
static void WwHandler(int, siginfo_t* si, void*) {
  uint8_t* a = (uint8_t*)si->si_addr;
  if (g_ww_page && a >= g_ww_page && a < g_ww_page + 4096) {
    g_ww_hits = g_ww_hits + 1;
    mprotect(g_ww_page, 4096, PROT_READ | PROT_WRITE);
    return;
  }
  signal(SIGSEGV, SIG_DFL);
}

static void Test3c_DmaBufExport() {
  printf("\n== 3c. Vulkan-allocated memory exported as dma-buf / opaque fd, mmapped by us ==\n");
  VkExternalMemoryHandleTypeFlagBits ht;
  if (C.Has(VK_EXT_EXTERNAL_MEMORY_DMA_BUF_EXTENSION_NAME)) ht = VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
  else if (C.Has(VK_KHR_EXTERNAL_MEMORY_FD_EXTENSION_NAME)) ht = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;
  else { printf("  neither VK_EXT_external_memory_dma_buf nor VK_KHR_external_memory_fd\n"); return; }
  printf("  handle type %s\n", ht == VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT ? "DMA_BUF" : "OPAQUE_FD");
  if (!Room(512 * MiB, "export")) return;
  g_base_avail = MemAvailKB();
  VkMemoryRequirements req;
  VkBuffer b = MakeBuffer(512 * MiB, ht, &req);
  int t = b ? FindType(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) : -1;
  if (t < 0) { printf("  no host-visible type for exportable buffer\n"); if (b) vkDestroyBuffer(C.dev, b, nullptr); return; }
  {
    int tc = FindType(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    printf("  exportable 512 MiB buffer: memoryTypeBits=0x%x, first HOST_VISIBLE type %d [%s], first HOST_COHERENT type %d\n",
           req.memoryTypeBits, t, MemFlags(C.mp.memoryTypes[t].propertyFlags).c_str(), tc);
    if (tc >= 0) t = tc;  // prefer coherent: guest CPU writes must be visible to the GPU without flushes
    printf("  using type %d [%s]\n", t, MemFlags(C.mp.memoryTypes[t].propertyFlags).c_str());
  }
  VkExportMemoryAllocateInfo ex{VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO};
  ex.handleTypes = ht;
  VkMemoryDedicatedAllocateInfo ded{VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO};  // OPAQUE_FD is DEDICATED_ONLY
  ded.buffer = b;
  ex.pNext = &ded;
  VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
  ai.pNext = &ex;
  ai.allocationSize = req.size;
  ai.memoryTypeIndex = (uint32_t)t;
  VkDeviceMemory m;
  if (VKCHK(vkAllocateMemory(C.dev, &ai, nullptr, &m))) { vkDestroyBuffer(C.dev, b, nullptr); return; }
  Snap("  after exportable alloc", false);
  VKCHK(vkBindBufferMemory(C.dev, b, m, 0));
  auto getFd = (PFN_vkGetMemoryFdKHR)vkGetDeviceProcAddr(C.dev, "vkGetMemoryFdKHR");
  VkMemoryGetFdInfoKHR gi{VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR};
  gi.memory = m;
  gi.handleType = ht;
  int fd = -1;
  VkResult r = getFd ? getFd(C.dev, &gi, &fd) : VK_ERROR_EXTENSION_NOT_PRESENT;
  printf("  vkGetMemoryFdKHR=%d fd=%d\n", (int)r, fd);
  void* vp = nullptr;
  VKCHK(vkMapMemory(C.dev, m, 0, VK_WHOLE_SIZE, 0, &vp));
  if (fd >= 0) {
    struct stat st{};
    fstat(fd, &st);
    char lnk[128] = {}, pth[64];
    snprintf(pth, sizeof pth, "/proc/self/fd/%d", fd);
    readlink(pth, lnk, sizeof lnk - 1);
    printf("  exported fd -> %s (st_size=%lld)\n", lnk, (long long)st.st_size);
    uint8_t* v0 = (uint8_t*)MapAligned(fd, 512 * MiB, 0, 2 * MiB);  // full view, MAP_FIXED into a reservation
    printf("  mmap(fd) full 512 MiB MAP_FIXED -> %p (errno %d)\n", v0, errno);
    if (v0) munmap(v0, 512 * MiB);
    uint8_t* v1 = (uint8_t*)MapAligned(fd, 16 * MiB, 0, 1 * MiB);
    uint8_t* v2 = (uint8_t*)MapAligned(fd, 16 * MiB, 64 * MiB, 1 * MiB);
    printf("  mmap(fd) @0 -> %p, @64MiB -> %p (errno %d)\n", v1, v2, errno);
    if (v1 && vp) {
      *(volatile uint32_t*)(v1 + 0x80) = 0xD00D0001;
      printf("  fd view -> vkMapMemory view alias: %s\n",
             *(volatile uint32_t*)((uint8_t*)vp + 0x80) == 0xD00D0001 ? "ok" : "FAIL");
      CoherencyCheck(b, (volatile uint32_t*)v1, "(exported fd, our mmap)");
    }
    if (v2 && vp) {
      *(volatile uint32_t*)(v2 + 0x80) = 0xD00D0002;
      printf("  fd offset view alias: %s\n",
             *(volatile uint32_t*)((uint8_t*)vp + 64 * MiB + 0x80) == 0xD00D0002 ? "ok" : "FAIL");
    }
    if (v1) munmap(v1, 16 * MiB);
    if (v2) munmap(v2, 16 * MiB);
    // Guest-view requirements: 4 KiB-granular offsets, and mprotect + SIGSEGV write-watch on a dma-buf view.
    uint8_t* v4 = (uint8_t*)MapAligned(fd, 1 * MiB, 0x3000, 4096);
    if (v4 && vp) {
      *(volatile uint32_t*)(v4 + 0x10) = 0xD00D0004;
      printf("  4 KiB-granular offset view (@0x3000): %s\n",
             *(volatile uint32_t*)((uint8_t*)vp + 0x3000 + 0x10) == 0xD00D0004 ? "ok" : "FAIL");
      g_ww_page = v4;
      g_ww_hits = 0;
      struct sigaction sa{}, old{};
      sa.sa_sigaction = WwHandler;
      sa.sa_flags = SA_SIGINFO;
      sigaction(SIGSEGV, &sa, &old);
      int pr = mprotect(v4, 4096, PROT_READ);
      *(volatile uint32_t*)(v4 + 0x20) = 0xD00D0005;  // faults once, handler restores RW, store retried
      sigaction(SIGSEGV, &old, nullptr);
      printf("  mprotect(PROT_READ)=%d on dma-buf view, write-watch hits=%d, store landed: %s\n", pr, g_ww_hits,
             *(volatile uint32_t*)((uint8_t*)vp + 0x3000 + 0x20) == 0xD00D0005 ? "ok" : "FAIL");
    } else {
      printf("  4 KiB-granular offset view (@0x3000): mmap FAILED errno %d\n", errno);
    }
    if (v4) munmap(v4, 1 * MiB);
    close(fd);
  }
  if (vp) vkUnmapMemory(C.dev, m);
  vkDestroyBuffer(C.dev, b, nullptr);
  vkFreeMemory(C.dev, m, nullptr);
  Snap("  after free", false);
  sleep(3);
  Snap("  3 s after free", false);
}

// ---------------------------------------------------------------------------------------------
// 3d. Guest-physical-style backing built from N AHB BLOB chunks: one PROT_NONE reservation, each
// chunk's dma-buf fd mapped MAP_FIXED back to back, each chunk imported as its own VkBuffer.
static void Test3d_AhbChunks(int chunks, VkDeviceSize chunk) {
  printf("\n== 3d. %d x %llu MiB AHB chunks MAP_FIXED into one contiguous reservation ==\n", chunks,
         (unsigned long long)(chunk / MiB));
  if (!Room(chunks * chunk, "ahb chunks")) return;
  auto getAHBProps = (PFN_vkGetAndroidHardwareBufferPropertiesANDROID)vkGetDeviceProcAddr(
      C.dev, "vkGetAndroidHardwareBufferPropertiesANDROID");
  void* nw = dlopen("libnativewindow.so", RTLD_NOW);
  auto getNH = nw ? (const NativeHandle* (*)(const AHardwareBuffer*))dlsym(nw, "AHardwareBuffer_getNativeHandle") : nullptr;
  if (!getNH) { printf("  AHardwareBuffer_getNativeHandle unavailable\n"); return; }
  const size_t total = (size_t)chunks * chunk;
  uint8_t* base = (uint8_t*)MapAligned(-1, total, 0, 2 * MiB);
  if (!base) { printf("  reservation failed\n"); return; }
  mprotect(base, total, PROT_NONE);
  g_base_avail = MemAvailKB();
  std::vector<AHardwareBuffer*> ahbs(chunks, nullptr);
  std::vector<VkBuffer> bufs(chunks, VK_NULL_HANDLE);
  std::vector<VkDeviceMemory> mems(chunks, VK_NULL_HANDLE);
  int ok = 0;
  for (int i = 0; i < chunks; i++) {
    AHardwareBuffer_Desc d{};
    d.width = (uint32_t)chunk;
    d.height = 1;
    d.layers = 1;
    d.format = AHARDWAREBUFFER_FORMAT_BLOB;
    d.usage = AHARDWAREBUFFER_USAGE_GPU_DATA_BUFFER | AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN |
              AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN;
    if (AHardwareBuffer_allocate(&d, &ahbs[i]) != 0) { printf("  chunk %d: allocate failed\n", i); break; }
    const NativeHandle* nh = getNH(ahbs[i]);
    void* m = mmap(base + i * chunk, chunk, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, nh->data[0], 0);
    if (m == MAP_FAILED) { printf("  chunk %d: MAP_FIXED of dma-buf failed errno %d\n", i, errno); break; }
    VkAndroidHardwareBufferPropertiesANDROID pr{VK_STRUCTURE_TYPE_ANDROID_HARDWARE_BUFFER_PROPERTIES_ANDROID};
    getAHBProps(C.dev, ahbs[i], &pr);
    VkMemoryRequirements req;
    bufs[i] = MakeBuffer(chunk, VK_EXTERNAL_MEMORY_HANDLE_TYPE_ANDROID_HARDWARE_BUFFER_BIT_ANDROID, &req);
    int t = FindType(req.memoryTypeBits & pr.memoryTypeBits, 0);
    VkImportAndroidHardwareBufferInfoANDROID imp{VK_STRUCTURE_TYPE_IMPORT_ANDROID_HARDWARE_BUFFER_INFO_ANDROID};
    imp.buffer = ahbs[i];
    VkMemoryDedicatedAllocateInfo ded{VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO};
    ded.buffer = bufs[i];
    imp.pNext = &ded;
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.pNext = &imp;
    ai.allocationSize = pr.allocationSize;
    ai.memoryTypeIndex = (uint32_t)t;
    if (t < 0 || VKCHK(vkAllocateMemory(C.dev, &ai, nullptr, &mems[i])) ||
        VKCHK(vkBindBufferMemory(C.dev, bufs[i], mems[i], 0)))
      break;
    ok++;
  }
  Snap("  after chunks allocated+mapped+imported");
  printf("  chunks ok: %d/%d, reservation %p..%p\n", ok, chunks, base, base + total);
  for (int i = 0; i < ok; i++) {
    char tag[64];
    snprintf(tag, sizeof tag, "(chunk %d via guest-style MAP_FIXED view)", i);
    CoherencyCheck(bufs[i], (volatile uint32_t*)(base + i * chunk), tag);
  }
  if (ok == chunks && Room(128 * MiB, "touch")) {
    memset(base + chunk - 64 * MiB, 0x3C, 128 * MiB);  // straddles a chunk boundary
    bool same = base[chunk - 1] == 0x3C && base[chunk] == 0x3C;
    Snap("  after CPU touch 128 MiB across chunk boundary");
    printf("  cross-chunk contiguous CPU write: %s\n", same ? "ok" : "FAIL");
  }
  for (int i = 0; i < chunks; i++) {
    if (mems[i]) vkFreeMemory(C.dev, mems[i], nullptr);
    if (bufs[i]) vkDestroyBuffer(C.dev, bufs[i], nullptr);
  }
  munmap(base, total);
  for (auto a : ahbs)
    if (a) AHardwareBuffer_release(a);
  Snap("  after release");
}

// ---------------------------------------------------------------------------------------------
// 4. CPU bandwidth through each candidate backing (uncached/write-combined mappings would make guest
// CPU reads of guest memory very slow, so zero-copy is only viable on a cached mapping).
static double NowS() {
  timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec + ts.tv_nsec * 1e-9;
}
static void Bw(const char* label, uint8_t* p, size_t n) {
  if (!p) { printf("  %-46s (unavailable)\n", label); return; }
  double bw = 0, br = 0;
  volatile uint64_t sink = 0;
  for (int rep = 0; rep < 3; rep++) {
    double t0 = NowS();
    memset(p, rep + 1, n);
    double t1 = NowS();
    uint64_t acc = 0;
    const uint64_t* q = (const uint64_t*)p;
    for (size_t i = 0; i < n / 8; i += 4) acc += q[i] ^ q[i + 1] ^ q[i + 2] ^ q[i + 3];
    double t2 = NowS();
    sink = sink + acc;
    bw = std::max(bw, n / (t1 - t0) / 1e6);
    br = std::max(br, n / (t2 - t1) / 1e6);
  }
  printf("  %-46s write %7.0f MB/s  read %7.0f MB/s\n", label, bw, br);
}
static void Test4_Bandwidth() {
  printf("\n== 4. CPU bandwidth per backing (64 MiB, best of 3) ==\n");
  const size_t n = 64 * MiB;
  if (!Room(6 * n, "bw")) return;
  uint8_t* anon = (uint8_t*)mmap(nullptr, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  Bw("anonymous mmap (baseline)", anon, n);
  munmap(anon, n);
  int mfd = memfd_create("bw", MFD_CLOEXEC);
  ftruncate(mfd, n);
  uint8_t* mf = (uint8_t*)mmap(nullptr, n, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
  Bw("memfd MAP_SHARED (current guest backing)", mf == MAP_FAILED ? nullptr : mf, n);
  munmap(mf, n);
  close(mfd);
  VkMemoryRequirements req;
  for (int t : {2, 4, 1}) {
    VkBuffer b = MakeBuffer(n, 0, &req);
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = (uint32_t)t;
    VkDeviceMemory m = VK_NULL_HANDLE;
    void* p = nullptr;
    char lbl[96];
    snprintf(lbl, sizeof lbl, "vkMapMemory type %d [%s]", t, MemFlags(C.mp.memoryTypes[t].propertyFlags).c_str());
    if (vkAllocateMemory(C.dev, &ai, nullptr, &m) == VK_SUCCESS && vkMapMemory(C.dev, m, 0, VK_WHOLE_SIZE, 0, &p) == VK_SUCCESS)
      Bw(lbl, (uint8_t*)p, n);
    else
      Bw(lbl, nullptr, n);
    if (m) vkFreeMemory(C.dev, m, nullptr);
    vkDestroyBuffer(C.dev, b, nullptr);
  }
  {  // exported OPAQUE_FD (type 4), our own mmap of the dma-buf
    VkBuffer b = MakeBuffer(n, VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT, &req);
    VkExportMemoryAllocateInfo ex{VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO};
    ex.handleTypes = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;
    VkMemoryDedicatedAllocateInfo ded{VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO};
    ded.buffer = b;
    ex.pNext = &ded;
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.pNext = &ex;
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = (uint32_t)FindType(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
    VkDeviceMemory m = VK_NULL_HANDLE;
    int fd = -1;
    if (vkAllocateMemory(C.dev, &ai, nullptr, &m) == VK_SUCCESS) {
      auto getFd = (PFN_vkGetMemoryFdKHR)vkGetDeviceProcAddr(C.dev, "vkGetMemoryFdKHR");
      VkMemoryGetFdInfoKHR gi{VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR};
      gi.memory = m;
      gi.handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT;
      getFd(C.dev, &gi, &fd);
    }
    uint8_t* v = fd >= 0 ? (uint8_t*)MapAligned(fd, n, 0, 2 * MiB) : nullptr;
    Bw("exported OPAQUE_FD type 4, dma-buf mmap", v, n);
    if (v) munmap(v, n);
    if (fd >= 0) close(fd);
    if (m) vkFreeMemory(C.dev, m, nullptr);
    vkDestroyBuffer(C.dev, b, nullptr);
  }
  void* nw = dlopen("libnativewindow.so", RTLD_NOW);
  auto getNH = nw ? (const NativeHandle* (*)(const AHardwareBuffer*))dlsym(nw, "AHardwareBuffer_getNativeHandle") : nullptr;
  struct { const char* n; uint64_t u; } av[] = {
      {"AHB GPU_DATA|CPU_*_OFTEN", AHARDWAREBUFFER_USAGE_GPU_DATA_BUFFER | AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN |
                                       AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN},
      {"AHB GPU_DATA|CPU_*_RARELY", AHARDWAREBUFFER_USAGE_GPU_DATA_BUFFER | AHARDWAREBUFFER_USAGE_CPU_READ_RARELY |
                                        AHARDWAREBUFFER_USAGE_CPU_WRITE_RARELY}};
  for (auto& a : av) {
    AHardwareBuffer_Desc d{};
    d.width = (uint32_t)n;
    d.height = 1;
    d.layers = 1;
    d.format = AHARDWAREBUFFER_FORMAT_BLOB;
    d.usage = a.u;
    AHardwareBuffer* ahb = nullptr;
    char lbl[96];
    if (AHardwareBuffer_allocate(&d, &ahb) != 0) { snprintf(lbl, sizeof lbl, "%s", a.n); Bw(lbl, nullptr, n); continue; }
    void* cpu = nullptr;
    snprintf(lbl, sizeof lbl, "%s, lock ptr", a.n);
    if (AHardwareBuffer_lock(ahb, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN | AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN, -1, nullptr,
                             &cpu) == 0) {
      Bw(lbl, (uint8_t*)cpu, n);
      AHardwareBuffer_unlock(ahb, nullptr);
    } else {
      Bw(lbl, nullptr, n);
    }
    const NativeHandle* nh = getNH ? getNH(ahb) : nullptr;
    uint8_t* v = nh && nh->numFds > 0 ? (uint8_t*)MapAligned(nh->data[0], n, 0, 2 * MiB) : nullptr;
    snprintf(lbl, sizeof lbl, "%s, dma-buf mmap", a.n);
    Bw(lbl, v, n);
    if (v) munmap(v, n);
    AHardwareBuffer_release(ahb);
  }
  Snap("  bandwidth tests done", false);
}

// ---------------------------------------------------------------------------------------------
// 5. Sparse features + dependent random-read latency (guest code is latency-bound, not streaming).
static void Lat(const char* label, uint8_t* p, size_t nmax) {
  if (!p) { printf("  %-46s (unavailable)\n", label); return; }
  for (size_t n : {(size_t)256 * 1024, nmax}) {
  const size_t line = 64, cnt = n / line;
  std::vector<uint32_t> perm(cnt);
  for (size_t i = 0; i < cnt; i++) perm[i] = (uint32_t)i;
  uint64_t s = 0x9E3779B97F4A7C15ull;
  for (size_t i = cnt - 1; i > 0; i--) {
    s ^= s << 13; s ^= s >> 7; s ^= s << 17;
    std::swap(perm[i], perm[s % (i + 1)]);
  }
  for (size_t i = 0; i < cnt; i++) *(uint64_t*)(p + (size_t)perm[i] * line) = (uint64_t)perm[(i + 1) % cnt] * line;
  const size_t steps = 4 * 1000 * 1000;
  double best = 1e9;
  volatile uint64_t sink = 0;
  for (int rep = 0; rep < 3; rep++) {
    uint64_t off = (uint64_t)perm[0] * line;
    double t0 = NowS();
    for (size_t i = 0; i < steps; i++) off = *(volatile uint64_t*)(p + off);
    double t1 = NowS();
    sink = sink + off;
    best = std::min(best, (t1 - t0) * 1e9 / steps);
  }
  printf("  %-46s ws %6zu KiB random dependent load %6.1f ns\n", label, n / 1024, best);
  }
}
static void Test5_FeatLat() {
  VkPhysicalDeviceFeatures f;
  vkGetPhysicalDeviceFeatures(C.pd, &f);
  printf("\n== 5a. sparse features ==\n  sparseBinding=%u sparseResidencyBuffer=%u sparseResidencyAliased=%u\n", f.sparseBinding,
         f.sparseResidencyBuffer, f.sparseResidencyAliased);
  printf("\n== 5b. random dependent-load latency (256 KiB and 32 MiB working sets, 64 B stride, best of 3) ==\n");
  const size_t n = 32 * MiB;
  if (!Room(4 * n, "lat")) return;
  int mfd = memfd_create("lat", MFD_CLOEXEC);
  ftruncate(mfd, n);
  uint8_t* mf = (uint8_t*)mmap(nullptr, n, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
  Lat("memfd MAP_SHARED (current guest backing)", mf == MAP_FAILED ? nullptr : mf, n);
  munmap(mf, n);
  close(mfd);
  VkMemoryRequirements req;
  for (int t : {1, 2, 4}) {
    VkBuffer b = MakeBuffer(n, 0, &req);
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = (uint32_t)t;
    VkDeviceMemory m = VK_NULL_HANDLE;
    void* p = nullptr;
    char lbl[96];
    snprintf(lbl, sizeof lbl, "vkMapMemory type %d [%s]", t, MemFlags(C.mp.memoryTypes[t].propertyFlags).c_str());
    if (vkAllocateMemory(C.dev, &ai, nullptr, &m) == VK_SUCCESS && vkMapMemory(C.dev, m, 0, VK_WHOLE_SIZE, 0, &p) == VK_SUCCESS)
      Lat(lbl, (uint8_t*)p, n);
    else
      Lat(lbl, nullptr, n);
    if (m) vkFreeMemory(C.dev, m, nullptr);
    vkDestroyBuffer(C.dev, b, nullptr);
  }
  Snap("  latency tests done", false);
}

// ---------------------------------------------------------------------------------------------
int main(int argc, char** argv) {
  setvbuf(stdout, nullptr, _IOLBF, 0);
  g_base_avail = MemAvailKB();
  printf("vkmemprobe pid=%d MemAvailable=%ld MiB\n", getpid(), g_base_avail / 1024);
  if (g_base_avail < kFloorKB + 1024 * 1024) { printf("MemAvailable too low to start\n"); return 2; }

  VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
  app.pApplicationName = "vkmemprobe";
  app.apiVersion = VK_API_VERSION_1_1;
  VkInstanceCreateInfo ici{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
  ici.pApplicationInfo = &app;
  if (VKCHK(vkCreateInstance(&ici, nullptr, &C.inst))) return 1;
  uint32_t n = 0;
  vkEnumeratePhysicalDevices(C.inst, &n, nullptr);
  if (!n) { printf("no physical device\n"); return 1; }
  std::vector<VkPhysicalDevice> pds(n);
  vkEnumeratePhysicalDevices(C.inst, &n, pds.data());
  C.pd = pds[0];

  VkPhysicalDeviceMaintenance3Properties m3{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_3_PROPERTIES};
  VkPhysicalDeviceProperties2 p2{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2};
  p2.pNext = &m3;
  vkGetPhysicalDeviceProperties2(C.pd, &p2);
  C.props = p2.properties;
  const auto& L = C.props.limits;
  printf("\n== device ==\n  %s api %u.%u.%u driver 0x%x vendor 0x%x device 0x%x\n", C.props.deviceName,
         VK_VERSION_MAJOR(C.props.apiVersion), VK_VERSION_MINOR(C.props.apiVersion), VK_VERSION_PATCH(C.props.apiVersion),
         C.props.driverVersion, C.props.vendorID, C.props.deviceID);
  printf("  maxStorageBufferRange=%u (%.1f MiB) maxUniformBufferRange=%u maxMemoryAllocationCount=%u\n",
         L.maxStorageBufferRange, L.maxStorageBufferRange / 1048576.0, L.maxUniformBufferRange,
         L.maxMemoryAllocationCount);
  printf("  maxMemoryAllocationSize=%llu (%.1f MiB) minStorageBufferOffsetAlignment=%llu nonCoherentAtomSize=%llu\n",
         (unsigned long long)m3.maxMemoryAllocationSize, m3.maxMemoryAllocationSize / 1048576.0,
         (unsigned long long)L.minStorageBufferOffsetAlignment, (unsigned long long)L.nonCoherentAtomSize);

  vkGetPhysicalDeviceMemoryProperties(C.pd, &C.mp);
  printf("\n== 1. memory heaps / types ==\n");
  for (uint32_t i = 0; i < C.mp.memoryHeapCount; i++)
    printf("  heap %u: %.1f MiB flags=0x%x%s\n", i, C.mp.memoryHeaps[i].size / 1048576.0, C.mp.memoryHeaps[i].flags,
           (C.mp.memoryHeaps[i].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) ? " DEVICE_LOCAL" : "");
  bool uma = false;
  for (uint32_t i = 0; i < C.mp.memoryTypeCount; i++) {
    VkMemoryPropertyFlags f = C.mp.memoryTypes[i].propertyFlags;
    const VkMemoryPropertyFlags u = VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT | VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                    VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    uma |= (f & u) == u;
    printf("  type %u: heap %u [%s]\n", i, C.mp.memoryTypes[i].heapIndex, MemFlags(f).c_str());
  }
  printf("  DEVICE_LOCAL|HOST_VISIBLE|HOST_COHERENT type present: %s\n", uma ? "YES (UMA)" : "no");

  vkEnumerateDeviceExtensionProperties(C.pd, nullptr, &n, nullptr);
  std::vector<VkExtensionProperties> ep(n);
  vkEnumerateDeviceExtensionProperties(C.pd, nullptr, &n, ep.data());
  for (auto& e : ep) C.exts.push_back(e.extensionName);
  printf("\n== device extensions (%u) ==\n ", n);
  for (auto& e : C.exts) printf(" %s", e.c_str());
  printf("\n");
  const char* want[] = {VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME,
                        VK_ANDROID_EXTERNAL_MEMORY_ANDROID_HARDWARE_BUFFER_EXTENSION_NAME,
                        VK_EXT_QUEUE_FAMILY_FOREIGN_EXTENSION_NAME,
                        VK_KHR_SAMPLER_YCBCR_CONVERSION_EXTENSION_NAME,
                        VK_KHR_EXTERNAL_MEMORY_EXTENSION_NAME,
                        VK_KHR_DEDICATED_ALLOCATION_EXTENSION_NAME,
                        VK_KHR_GET_MEMORY_REQUIREMENTS_2_EXTENSION_NAME,
                        VK_KHR_EXTERNAL_MEMORY_FD_EXTENSION_NAME,
                        VK_EXT_EXTERNAL_MEMORY_DMA_BUF_EXTENSION_NAME};
  std::vector<const char*> en;
  printf("  key extensions:");
  for (auto w : want) {
    bool h = C.Has(w);
    printf(" %s=%s", w, h ? "yes" : "no");
    if (h) en.push_back(w);
  }
  printf("\n");

  // external buffer properties for storage usage
  printf("  external buffer properties (STORAGE|TRANSFER usage):\n");
  struct { VkExternalMemoryHandleTypeFlagBits t; const char* n; bool ok; } hts[] = {
      {VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT, "HOST_ALLOCATION", C.Has(VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME)},
      {VK_EXTERNAL_MEMORY_HANDLE_TYPE_ANDROID_HARDWARE_BUFFER_BIT_ANDROID, "ANDROID_HARDWARE_BUFFER",
       C.Has(VK_ANDROID_EXTERNAL_MEMORY_ANDROID_HARDWARE_BUFFER_EXTENSION_NAME)},
      {VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT, "DMA_BUF", C.Has(VK_EXT_EXTERNAL_MEMORY_DMA_BUF_EXTENSION_NAME)},
      {VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT, "OPAQUE_FD", C.Has(VK_KHR_EXTERNAL_MEMORY_FD_EXTENSION_NAME)}};
  for (auto& h : hts) {
    if (!h.ok) continue;
    VkPhysicalDeviceExternalBufferInfo bi{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTERNAL_BUFFER_INFO};
    bi.usage = kUsage;
    bi.handleType = h.t;
    VkExternalBufferProperties bp{VK_STRUCTURE_TYPE_EXTERNAL_BUFFER_PROPERTIES};
    vkGetPhysicalDeviceExternalBufferProperties(C.pd, &bi, &bp);
    auto f = bp.externalMemoryProperties.externalMemoryFeatures;
    printf("    %-24s features=0x%x%s%s%s\n", h.n, f, (f & VK_EXTERNAL_MEMORY_FEATURE_DEDICATED_ONLY_BIT) ? " DEDICATED_ONLY" : "",
           (f & VK_EXTERNAL_MEMORY_FEATURE_EXPORTABLE_BIT) ? " EXPORTABLE" : "",
           (f & VK_EXTERNAL_MEMORY_FEATURE_IMPORTABLE_BIT) ? " IMPORTABLE" : "");
  }

  uint32_t qn = 0;
  vkGetPhysicalDeviceQueueFamilyProperties(C.pd, &qn, nullptr);
  std::vector<VkQueueFamilyProperties> qp(qn);
  vkGetPhysicalDeviceQueueFamilyProperties(C.pd, &qn, qp.data());
  for (uint32_t i = 0; i < qn; i++)
    if (qp[i].queueFlags & (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) { C.qf = i; break; }
  float prio = 1.0f;
  VkDeviceQueueCreateInfo qci{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
  qci.queueFamilyIndex = C.qf;
  qci.queueCount = 1;
  qci.pQueuePriorities = &prio;
  VkDeviceCreateInfo dci{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
  dci.queueCreateInfoCount = 1;
  dci.pQueueCreateInfos = &qci;
  dci.enabledExtensionCount = (uint32_t)en.size();
  dci.ppEnabledExtensionNames = en.data();
  if (VKCHK(vkCreateDevice(C.pd, &dci, nullptr, &C.dev))) return 1;
  vkGetDeviceQueue(C.dev, C.qf, 0, &C.q);
  VkCommandPoolCreateInfo pci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
  pci.queueFamilyIndex = C.qf;
  pci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
  vkCreateCommandPool(C.dev, &pci, nullptr, &C.pool);
  {
    VkMemoryRequirements req;
    C.rb = MakeBuffer(64 * 1024, 0, &req);
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = (uint32_t)FindType(req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                                                    VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    vkAllocateMemory(C.dev, &ai, nullptr, &C.rbm);
    vkBindBufferMemory(C.dev, C.rb, C.rbm, 0);
    vkMapMemory(C.dev, C.rbm, 0, VK_WHOLE_SIZE, 0, (void**)&C.rbp);
  }
  Snap("device created (baseline)");

  // usage: vkmemprobe [base | export | ahb <MiB> <variant 0-4> <isSupported 0/1>]  (no arg = base)
  const std::string mode = argc > 1 ? argv[1] : "base";
  if (mode == "base") {
    Test2_AllocPerType();
    Test3a_HostImport();
  } else if (mode == "export") {
    Test3c_DmaBufExport();
  } else if (mode == "bw") {
    Test4_Bandwidth();
  } else if (mode == "lat") {
    Test5_FeatLat();
  } else if (mode == "chunks") {
    Test3d_AhbChunks(argc > 2 ? atoi(argv[2]) : 4, (VkDeviceSize)(argc > 3 ? atoll(argv[3]) : 128) * MiB);
  } else if (mode == "ahb") {
    Test3b_AHB((VkDeviceSize)(argc > 2 ? atoll(argv[2]) : 512) * MiB, argc > 3 ? atoi(argv[3]) : 0,
               argc > 4 ? atoi(argv[4]) != 0 : false);
  }

  vkUnmapMemory(C.dev, C.rbm);
  vkDestroyBuffer(C.dev, C.rb, nullptr);
  vkFreeMemory(C.dev, C.rbm, nullptr);
  vkDestroyCommandPool(C.dev, C.pool, nullptr);
  vkDestroyDevice(C.dev, nullptr);
  vkDestroyInstance(C.inst, nullptr);
  g_base_avail = MemAvailKB();
  printf("\nDONE MemAvailable=%ld MiB\n", g_base_avail / 1024);
  return 0;
}
