// Standalone test of the aarch64 fiber switch used in rexglue-sdk/src/core/fiber_posix.cpp (Android port).
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <thread>
#include <vector>

extern "C" void rex_fiber_switch(void** save_sp, void* new_sp);
asm(R"(
  .text
  .p2align 4
  .globl rex_fiber_switch
  .hidden rex_fiber_switch
  .type rex_fiber_switch, %function
rex_fiber_switch:
  sub sp, sp, #160
  stp x19, x20, [sp, #0]
  stp x21, x22, [sp, #16]
  stp x23, x24, [sp, #32]
  stp x25, x26, [sp, #48]
  stp x27, x28, [sp, #64]
  stp x29, x30, [sp, #80]
  stp d8,  d9,  [sp, #96]
  stp d10, d11, [sp, #112]
  stp d12, d13, [sp, #128]
  stp d14, d15, [sp, #144]
  mov x9, sp
  str x9, [x0]
  mov sp, x1
  ldp x19, x20, [sp, #0]
  ldp x21, x22, [sp, #16]
  ldp x23, x24, [sp, #32]
  ldp x25, x26, [sp, #48]
  ldp x27, x28, [sp, #64]
  ldp x29, x30, [sp, #80]
  ldp d8,  d9,  [sp, #96]
  ldp d10, d11, [sp, #112]
  ldp d12, d13, [sp, #128]
  ldp d14, d15, [sp, #144]
  add sp, sp, #160
  ret
  .size rex_fiber_switch, .-rex_fiber_switch
)");

struct Fiber {
  void* sp = nullptr;
  std::vector<uint8_t> stack;
  void (*entry)(void*) = nullptr;
  void* arg = nullptr;
};
static thread_local Fiber* cur;
static void Tramp() {
  Fiber* f = cur;
  f->entry(f->arg);
  __builtin_trap();
}
static Fiber* Create(size_t n, void (*e)(void*), void* a) {
  auto* f = new Fiber();
  f->entry = e; f->arg = a; f->stack.resize(n);
  uintptr_t top = (reinterpret_cast<uintptr_t>(f->stack.data()) + n) & ~uintptr_t(15);
  uint8_t* frame = reinterpret_cast<uint8_t*>(top - 160);
  memset(frame, 0, 160);
  void (*t)() = &Tramp;
  memcpy(frame + 88, &t, sizeof(t));
  f->sp = frame;
  return f;
}
static void SwitchTo(Fiber* t) { Fiber* from = cur; cur = t; rex_fiber_switch(&from->sp, t->sp); }

static Fiber* g_main_f[4];
struct Ctx { Fiber* self; Fiber* back; double acc; long n; };
static void Worker(void* p) {
  auto* c = static_cast<Ctx*>(p);
  for (;;) {
    double local = 1.5;
    for (int i = 0; i < 10; ++i) local = local * 1.0000001 + i;  // exercise FP regs
    c->acc += local;
    ++c->n;
    SwitchTo(c->back);
  }
}

static int RunThread(int id) {
  Fiber* m = new Fiber();
  cur = m;
  Ctx a{nullptr, m, 0, 0}, b{nullptr, m, 0, 0};
  a.self = Create(256 * 1024, Worker, &a);
  b.self = Create(256 * 1024, Worker, &b);
  register double keep asm("d8") = 3.25;  // callee-saved FP survives switches
  long iters = 200000;
  for (long i = 0; i < iters; ++i) { SwitchTo(a.self); SwitchTo(b.self); }
  asm volatile("" : "+w"(keep));
  bool ok = a.n == iters && b.n == iters && keep == 3.25 && a.acc == b.acc;
  printf("thread %d: a.n=%ld b.n=%ld d8=%.2f acc_eq=%d -> %s\n", id, a.n, b.n, keep, a.acc == b.acc, ok ? "OK" : "FAIL");
  return ok ? 0 : 1;
}

int main() {
  int fails = 0;
  std::vector<std::thread> ts;
  int res[4] = {};
  for (int i = 0; i < 4; ++i) ts.emplace_back([i, &res] { res[i] = RunThread(i); });
  for (auto& t : ts) t.join();
  for (int r : res) fails += r;
  printf(fails ? "FIBER TEST FAIL\n" : "FIBER TEST PASS\n");
  return fails;
}
