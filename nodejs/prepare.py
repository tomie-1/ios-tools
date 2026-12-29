"""Apply the iOS 15 SDK, V8 W^X JIT/WASM, and RootHide libuv adjustments to a pinned Node checkout."""
from pathlib import Path
import json
import sys


def change(path, old, new, count=1):
    file = Path(path)
    data = file.read_text(encoding="utf-8")
    found = data.count(old)
    if found == 0:
        raise ValueError(f"Upstream changed in {file}: {old!r}")
    if count is not None and found != count:
        raise ValueError(f"Expected {count} match(es) in {file}, found {found}: {old!r}")
    file.write_text(
        data.replace(old, new) if count is None else data.replace(old, new, count),
        encoding="utf-8",
        newline="\n",
    )


if json.loads(Path("deps/npm/package.json").read_text(encoding="utf-8"))["version"] != sys.argv[1]:
    raise ValueError("Update bundled npm version in nodejs/versions")

# ---------------------------------------------------------------------------
# 1. iOS 15 SDK & Apple ld64 build compatibility
# ---------------------------------------------------------------------------

# gyp's iOS Make generator emits GNU linker flags for both toolsets.
for flag in ("--start-group", "--end-group"):
    change("tools/gyp/pylib/gyp/generator/make.py", " -Wl," + flag, "", count=None)

anchor = """['OS=="mac"', {
        'defines': ['_DARWIN_USE_64_BIT_INODE=1'],"""
change("common.gypi", anchor, """['OS=="ios"', {
        'link_settings': { 'libraries': [
          '-framework CoreFoundation', '-framework Security', '-framework CoreServices',
        ] },
      }],
      """ + anchor)

# Keep bundled roots. SecTrustSettings is a macOS-only API.
change("src/crypto/crypto_context.cc", "#ifdef __APPLE__",
       "#if defined(__APPLE__) && !defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)",
       count=None)
change("deps/cares/config/darwin/ares_config.h", "#define HAVE_SYS_RANDOM_H 1",
       "/* iOS SDK: use arc4random_buf. */")

# libc++ floating-point to_chars is unavailable on iOS 15.
writer = "deps/v8/src/profiler/output-stream-writer.h"
change(writer, "  template <typename T>\n  void AddNumber(T n) {", """  void AddNumber(double value) {
    char text[64];
    int n = std::snprintf(text, sizeof text, "%.17g", value);
    CHECK_GT(n, 0);
    CHECK_LT(n, static_cast<int>(sizeof text));
    AddString(text);
  }
  template <typename T>
  void AddNumber(T n) {""")
change(writer, "#include <charconv>", "#include <charconv>\n#include <cstdio>")

# ---------------------------------------------------------------------------
# 2. V8 13.6 native iOS 15 W^X JIT + WebAssembly (page-granular, MT-safe)
# ---------------------------------------------------------------------------
# On iOS 15.5 (A15 / Dopamine RootHide):
# - MAP_JIT returns EINVAL and pthread_jit_write_protect_np does not exist.
# - Plain RWX mmap silently downgrades to RW (execute triggers SIGBUS).
# - Per-page W^X mprotect (RW <-> RX) works cleanly with minimal entitlements
#   (com.apple.private.security.no-container only), both as root and mobile.
# We add a dedicated V8_HAS_IOS_WX_JIT_WRITE_PROTECT mode that flips only the
# exact 16KB OS pages covered by each V8 write scope, with page-level refcounts
# and synchronous CODE_SPACE sweeping so Worker threads never SIGBUS each other.

# (2a) build_config.h: define V8_HAS_IOS_WX_JIT_WRITE_PROTECT for iOS < 17.4 arm64.
change(
    "deps/v8/src/base/build_config.h",
    """#if defined(V8_OS_LINUX) && defined(V8_HOST_ARCH_X64)
#define V8_HAS_PKU_JIT_WRITE_PROTECT 1""",
    """// Pre-17.4 iOS arm64 W^X via page-granular mprotect (no MAP_JIT / APRR API).
#if defined(V8_HOST_ARCH_ARM64) && defined(V8_OS_IOS) && \\
    !V8_HAS_PTHREAD_JIT_WRITE_PROTECT && !V8_HAS_BECORE_JIT_WRITE_PROTECT
#define V8_HAS_IOS_WX_JIT_WRITE_PROTECT 1
#else
#define V8_HAS_IOS_WX_JIT_WRITE_PROTECT 0
#endif

#if defined(V8_OS_LINUX) && defined(V8_HOST_ARCH_X64)
#define V8_HAS_PKU_JIT_WRITE_PROTECT 1""",
)

# (2b) platform-posix.cc: do not request MAP_JIT on iOS (returns EINVAL on iOS 15).
change(
    "deps/v8/src/base/platform/platform-posix.cc",
    """#if V8_OS_DARWIN
  // MAP_JIT is required to obtain writable and executable pages when the""",
    """#if V8_OS_DARWIN && !defined(V8_OS_IOS)
  // MAP_JIT is required to obtain writable and executable pages when the""",
)

# (2c) trap-handler.h: disable WASM 8GB guard-region trap handler on iOS (same as Android).
change(
    "deps/v8/src/trap-handler/trap-handler.h",
    """#elif V8_TARGET_ARCH_ARM64 && V8_HOST_ARCH_ARM64 && \\
    ((V8_OS_LINUX && !V8_OS_ANDROID) || V8_OS_WIN || V8_OS_DARWIN)""",
    """#elif V8_TARGET_ARCH_ARM64 && V8_HOST_ARCH_ARM64 && \\
    ((V8_OS_LINUX && !V8_OS_ANDROID) || V8_OS_WIN || (V8_OS_DARWIN && !V8_OS_IOS))""",
)

# (2d) code-range.cc: commit/uncommit JS code chunks on demand instead of kRecommitOnly.
change(
    "deps/v8/src/heap/code-range.cc",
    """  if (v8_flags.jitless) {
    params.permissions = PageAllocator::Permission::kNoAccess;
    params.page_initialization_mode =
        base::PageInitializationMode::kAllocatedPagesCanBeUninitialized;
    params.page_freeing_mode = base::PageFreeingMode::kMakeInaccessible;
  } else {
    params.permissions = PageAllocator::Permission::kNoAccessWillJitLater;
    params.page_initialization_mode =
        base::PageInitializationMode::kRecommitOnly;
    params.page_freeing_mode = base::PageFreeingMode::kDiscard;
  }""",
    """  if (v8_flags.jitless) {
    params.permissions = PageAllocator::Permission::kNoAccess;
    params.page_initialization_mode =
        base::PageInitializationMode::kAllocatedPagesCanBeUninitialized;
    params.page_freeing_mode = base::PageFreeingMode::kMakeInaccessible;
  }
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  else {
    params.permissions = PageAllocator::Permission::kNoAccess;
    params.page_initialization_mode =
        base::PageInitializationMode::kAllocatedPagesCanBeUninitialized;
    params.page_freeing_mode = base::PageFreeingMode::kMakeInaccessible;
  }
#else
  else {
    params.permissions = PageAllocator::Permission::kNoAccessWillJitLater;
    params.page_initialization_mode =
        base::PageInitializationMode::kRecommitOnly;
    params.page_freeing_mode = base::PageFreeingMode::kDiscard;
  }
#endif""",
)

# (2e) mutable-page-metadata.h: initial executable chunk permissions must be RX (not RWX).
change(
    "deps/v8/src/heap/mutable-page-metadata.h",
    """  static PageAllocator::Permission GetCodeModificationPermission() {
    return v8_flags.jitless ? PageAllocator::kReadWrite
                            : PageAllocator::kReadWriteExecute;
  }""",
    """  static PageAllocator::Permission GetCodeModificationPermission() {
    if (v8_flags.jitless) return PageAllocator::kReadWrite;
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
    return PageAllocator::kReadExecute;
#else
    return PageAllocator::kReadWriteExecute;
#endif
  }""",
)

# (2f) wasm-code-manager.cc: commit WASM pages as RX with SetPermissions, and
# isolate import wrappers onto distinct commit pages on iOS W^X.
change(
    "deps/v8/src/wasm/wasm-code-manager.cc",
    """  bool success = GetPlatformPageAllocator()->RecommitPages(
      reinterpret_cast<void*>(region.begin()), region.size(),
      PageAllocator::kReadWriteExecute);""",
    """#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  bool success = SetPermissions(GetPlatformPageAllocator(), region.begin(),
                                region.size(), PageAllocator::kReadExecute);
#else
  bool success = GetPlatformPageAllocator()->RecommitPages(
      reinterpret_cast<void*>(region.begin()), region.size(),
      PageAllocator::kReadWriteExecute);
#endif""",
)
change(
    "deps/v8/src/wasm/wasm-code-manager.cc",
    """base::Vector<uint8_t> WasmCodeAllocator::AllocateForWrapper(size_t size) {
  return AllocateForCodeInRegion(nullptr, size, kUnrestrictedRegion);
}""",
    """base::Vector<uint8_t> WasmCodeAllocator::AllocateForWrapper(size_t size) {
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  size = RoundUp(size, CommitPageSize());
#endif
  return AllocateForCodeInRegion(nullptr, size, kUnrestrictedRegion);
}""",
)

# (2g) code-memory-access.h: declare IosJitPageWriteScope and wire into WritableJit* classes.
change(
    "deps/v8/src/common/code-memory-access.h",
    """class WritableJitPage;
class WritableJitAllocation;
class WritableJumpTablePair;""",
    """#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
class V8_EXPORT V8_NODISCARD IosJitPageWriteScope final {
 public:
  IosJitPageWriteScope(Address addr, size_t size);
  ~IosJitPageWriteScope();

  IosJitPageWriteScope(const IosJitPageWriteScope&) = delete;
  IosJitPageWriteScope& operator=(const IosJitPageWriteScope&) = delete;

 private:
  Address page_start_;
  size_t page_size_bytes_;
};
#endif  // V8_HAS_IOS_WX_JIT_WRITE_PROTECT

class WritableJitPage;
class WritableJitAllocation;
class WritableJumpTablePair;""",
)
change(
    "deps/v8/src/common/code-memory-access.h",
    """  std::optional<RwxMemoryWriteScope> write_scope_;
  std::optional<ThreadIsolation::JitPageReference> page_ref_;
  const ThreadIsolation::JitAllocation allocation_;""",
    """  std::optional<RwxMemoryWriteScope> write_scope_;
  std::optional<ThreadIsolation::JitPageReference> page_ref_;
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  std::optional<IosJitPageWriteScope> ios_write_scope_;
#endif
  const ThreadIsolation::JitAllocation allocation_;""",
)
change(
    "deps/v8/src/common/code-memory-access.h",
    """ private:
  RwxMemoryWriteScope write_scope_;
  ThreadIsolation::JitPageReference page_ref_;
};""",
    """ private:
  RwxMemoryWriteScope write_scope_;
  ThreadIsolation::JitPageReference page_ref_;
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  IosJitPageWriteScope ios_write_scope_;
#endif
};""",
)
change(
    "deps/v8/src/common/code-memory-access.h",
    """  RwxMemoryWriteScope write_scope_;
  std::optional<std::pair<ThreadIsolation::JitPageReference,
                          ThreadIsolation::JitPageReference>>
      jump_table_pages_;""",
    """  RwxMemoryWriteScope write_scope_;
  std::optional<std::pair<ThreadIsolation::JitPageReference,
                          ThreadIsolation::JitPageReference>>
      jump_table_pages_;
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  std::optional<IosJitPageWriteScope> ios_write_scope_jt_;
  std::optional<IosJitPageWriteScope> ios_write_scope_fjt_;
#endif""",
)

# (2h) code-memory-access-inl.h: initialize IosJitPageWriteScope in WritableJit* constructors.
change(
    "deps/v8/src/common/code-memory-access-inl.h",
    """      write_scope_("WritableJitAllocation"),
      page_ref_(ThreadIsolation::LookupJitPage(addr, size)),
      allocation_(source == JitAllocationSource::kRegister""",
    """      write_scope_("WritableJitAllocation"),
      page_ref_(ThreadIsolation::LookupJitPage(addr, size)),
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
      ios_write_scope_(std::in_place, addr, size),
#endif
      allocation_(source == JitAllocationSource::kRegister""",
)
change(
    "deps/v8/src/common/code-memory-access-inl.h",
    """WritableJitPage::WritableJitPage(Address addr, size_t size)
    : write_scope_("WritableJitPage"),
      page_ref_(ThreadIsolation::LookupJitPage(addr, size)) {}""",
    """WritableJitPage::WritableJitPage(Address addr, size_t size)
    : write_scope_("WritableJitPage"),
      page_ref_(ThreadIsolation::LookupJitPage(addr, size))
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
      ,
      ios_write_scope_(addr, size)
#endif
{}""",
)
change(
    "deps/v8/src/common/code-memory-access-inl.h",
    """      jump_table_pages_(ThreadIsolation::SplitJitPages(
          far_jump_table_address, far_jump_table_size, jump_table_address,
          jump_table_size)) {""",
    """      jump_table_pages_(ThreadIsolation::SplitJitPages(
          far_jump_table_address, far_jump_table_size, jump_table_address,
          jump_table_size))
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
      ,
      ios_write_scope_jt_(std::in_place, jump_table_address, jump_table_size),
      ios_write_scope_fjt_(std::in_place, far_jump_table_address,
                           far_jump_table_size)
#endif
{""",
)

# (2i) code-memory-access.cc: implement IosJitPageWriteScope with per-page refcount & coalescing.
change(
    "deps/v8/src/common/code-memory-access.cc",
    """#include <optional>""",
    """#include <optional>
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
#include <sys/mman.h>
#include <unordered_map>
#include <vector>
#endif""",
)
change(
    "deps/v8/src/common/code-memory-access.cc",
    """ThreadIsolation::TrustedData ThreadIsolation::trusted_data_;""",
    """ThreadIsolation::TrustedData ThreadIsolation::trusted_data_;

#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
namespace {

base::LazyMutex g_ios_wx_mutex = LAZY_MUTEX_INITIALIZER;

std::unordered_map<Address, int>* GetIosWxPageRefcounts() {
  static auto* map = new std::unordered_map<Address, int>();
  return map;
}

void IosMprotectCoalesced(Address start, size_t count, size_t page_size,
                          const uint8_t* need_flip, int prot) {
  size_t i = 0;
  while (i < count) {
    if (!need_flip[i]) {
      ++i;
      continue;
    }
    size_t run_start = i;
    while (i < count && need_flip[i]) ++i;
    Address run_addr = start + run_start * page_size;
    size_t run_len = (i - run_start) * page_size;
    int ret = mprotect(reinterpret_cast<void*>(run_addr), run_len, prot);
    CHECK_EQ(0, ret);
  }
}

}  // namespace

IosJitPageWriteScope::IosJitPageWriteScope(Address addr, size_t size)
    : page_start_(0), page_size_bytes_(0) {
  if (v8_flags.jitless || addr == 0 || size == 0) return;
  const size_t page_size = GetPlatformPageAllocator()->CommitPageSize();
  const Address start = RoundDown(addr, page_size);
  const Address end = RoundUp(addr + size, page_size);
  if (end <= start) return;
  const size_t count = (end - start) / page_size;
  page_start_ = start;
  page_size_bytes_ = end - start;

  uint8_t stack_flags[32];
  std::vector<uint8_t> heap_flags;
  uint8_t* need_flip = stack_flags;
  if (count > sizeof(stack_flags)) {
    heap_flags.resize(count);
    need_flip = heap_flags.data();
  }

  base::MutexGuard guard(g_ios_wx_mutex.Pointer());
  auto* refcounts = GetIosWxPageRefcounts();
  for (size_t i = 0; i < count; ++i) {
    Address page = start + i * page_size;
    int& rc = (*refcounts)[page];
    need_flip[i] = (rc == 0) ? 1 : 0;
    ++rc;
  }
  IosMprotectCoalesced(start, count, page_size, need_flip,
                       PROT_READ | PROT_WRITE);
}

IosJitPageWriteScope::~IosJitPageWriteScope() {
  if (page_size_bytes_ == 0) return;
  const size_t page_size = GetPlatformPageAllocator()->CommitPageSize();
  const size_t count = page_size_bytes_ / page_size;

  uint8_t stack_flags[32];
  std::vector<uint8_t> heap_flags;
  uint8_t* need_flip = stack_flags;
  if (count > sizeof(stack_flags)) {
    heap_flags.resize(count);
    need_flip = heap_flags.data();
  }

  base::MutexGuard guard(g_ios_wx_mutex.Pointer());
  auto* refcounts = GetIosWxPageRefcounts();
  for (size_t i = 0; i < count; ++i) {
    Address page = page_start_ + i * page_size;
    auto it = refcounts->find(page);
    CHECK(it != refcounts->end());
    CHECK_GT(it->second, 0);
    if (--it->second == 0) {
      refcounts->erase(it);
      need_flip[i] = 1;
    } else {
      need_flip[i] = 0;
    }
  }
  IosMprotectCoalesced(page_start_, count, page_size, need_flip,
                       PROT_READ | PROT_EXEC);
}
#endif  // V8_HAS_IOS_WX_JIT_WRITE_PROTECT""",
)

# (2j) Heap direct RwxMemoryWriteScope sites: guard exact page range with IosJitPageWriteScope.
change(
    "deps/v8/src/heap/memory-allocator.cc",
    """  if (executable) {
    RwxMemoryWriteScope scope("Initialize a new MemoryChunk.");
    chunk = new (chunk_info->chunk) MemoryChunk(flags, metadata);
  } else {""",
    """  if (executable) {
    RwxMemoryWriteScope scope("Initialize a new MemoryChunk.");
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
    IosJitPageWriteScope ios_scope(reinterpret_cast<Address>(chunk_info->chunk),
                                   sizeof(MemoryChunk));
#endif
    chunk = new (chunk_info->chunk) MemoryChunk(flags, metadata);
  } else {""",
    count=2,
)

change(
    "deps/v8/src/heap/memory-chunk.cc",
    """void MemoryChunk::SetFlagSlow(Flag flag) {
  if (executable()) {
    RwxMemoryWriteScope scope("Set a MemoryChunk flag in executable memory.");
    SetFlagUnlocked(flag);
  } else {
    SetFlagNonExecutable(flag);
  }
}

void MemoryChunk::ClearFlagSlow(Flag flag) {
  if (executable()) {
    RwxMemoryWriteScope scope("Clear a MemoryChunk flag in executable memory.");
    ClearFlagUnlocked(flag);
  } else {
    ClearFlagNonExecutable(flag);
  }
}""",
    """void MemoryChunk::SetFlagSlow(Flag flag) {
  if (executable()) {
    RwxMemoryWriteScope scope("Set a MemoryChunk flag in executable memory.");
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
    IosJitPageWriteScope ios_scope(address(), sizeof(MemoryChunk));
#endif
    SetFlagUnlocked(flag);
  } else {
    SetFlagNonExecutable(flag);
  }
}

void MemoryChunk::ClearFlagSlow(Flag flag) {
  if (executable()) {
    RwxMemoryWriteScope scope("Clear a MemoryChunk flag in executable memory.");
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
    IosJitPageWriteScope ios_scope(address(), sizeof(MemoryChunk));
#endif
    ClearFlagUnlocked(flag);
  } else {
    ClearFlagNonExecutable(flag);
  }
}""",
)
change(
    "deps/v8/src/heap/memory-chunk.cc",
    """  SetFlagsUnlocked(flags_to_set, flags_to_set);
  ClearFlagsUnlocked(flags_to_clear);
}""",
    """#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  std::optional<IosJitPageWriteScope> ios_scope;
  if (executable()) {
    ios_scope.emplace(address(), sizeof(MemoryChunk));
  }
#endif
  SetFlagsUnlocked(flags_to_set, flags_to_set);
  ClearFlagsUnlocked(flags_to_clear);
}""",
)

change(
    "deps/v8/src/heap/heap.cc",
    """  auto unmark_space = [](auto& space) {
    for (auto* page : space) {
      page->marking_bitmap()->template Clear<AccessMode::NON_ATOMIC>();
      page->Chunk()->SetMajorGCInProgress();
      page->SetLiveBytes(0);
    }
  };""",
    """  auto unmark_space = [](auto& space) {
    for (auto* page : space) {
      page->marking_bitmap()->template Clear<AccessMode::NON_ATOMIC>();
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
      std::optional<IosJitPageWriteScope> ios_scope;
      if (page->Chunk()->executable()) {
        ios_scope.emplace(page->ChunkAddress(), sizeof(MemoryChunk));
      }
#endif
      page->Chunk()->SetMajorGCInProgress();
      page->SetLiveBytes(0);
    }
  };""",
)
change(
    "deps/v8/src/heap/heap.cc",
    """  auto deactivate_space = [](auto& space) {
    for (auto* metadata : space) {
      metadata->Chunk()->ResetMajorGCInProgress();
    }
  };""",
    """  auto deactivate_space = [](auto& space) {
    for (auto* metadata : space) {
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
      std::optional<IosJitPageWriteScope> ios_scope;
      if (metadata->Chunk()->executable()) {
        ios_scope.emplace(metadata->ChunkAddress(), sizeof(MemoryChunk));
      }
#endif
      metadata->Chunk()->ResetMajorGCInProgress();
    }
  };""",
)

change(
    "deps/v8/src/heap/mark-compact.cc",
    """  std::optional<RwxMemoryWriteScope> scope;
  if (page->Chunk()->InCodeSpace()) {
    scope.emplace("For writing flags.");
  }
  page->Chunk()->ClearFlagUnlocked(MemoryChunk::BLACK_ALLOCATED);""",
    """  std::optional<RwxMemoryWriteScope> scope;
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  std::optional<IosJitPageWriteScope> ios_scope;
#endif
  if (page->Chunk()->InCodeSpace()) {
    scope.emplace("For writing flags.");
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
    ios_scope.emplace(page->ChunkAddress(), sizeof(MemoryChunk));
#endif
  }
  page->Chunk()->ClearFlagUnlocked(MemoryChunk::BLACK_ALLOCATED);""",
)

# Sweep CODE_SPACE synchronously during STW GC on iOS W^X so background sweeper
# threads never flip live CODE_SPACE pages to RW while JS is executing.
change(
    "deps/v8/src/heap/mark-compact.cc",
    """  sweeper_->StartMajorSweeping();
}""",
    """  sweeper_->StartMajorSweeping();
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  sweeper_->ParallelSweepSpace(CODE_SPACE,
                               Sweeper::SweepingMode::kLazyOrConcurrent);
#endif
}""",
)
change(
    "deps/v8/src/heap/sweeper.cc",
    """      DCHECK_NE(NEW_SPACE, space_id);
      if (!concurrent_sweeper.ConcurrentSweepSpace(space_id, delegate)) return;""",
    """      DCHECK_NE(NEW_SPACE, space_id);
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
      if (space_id == CODE_SPACE) continue;
#endif
      if (!concurrent_sweeper.ConcurrentSweepSpace(space_id, delegate)) return;""",
)
change(
    "deps/v8/src/heap/sweeper.cc",
    """  std::optional<RwxMemoryWriteScope> scope;
  if (page->Chunk()->executable()) {
    scope.emplace("For zeroing unused memory.");
  }""",
    """  std::optional<RwxMemoryWriteScope> scope;
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
  std::optional<IosJitPageWriteScope> ios_scope;
#endif
  if (page->Chunk()->executable()) {
    scope.emplace("For zeroing unused memory.");
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT
    ios_scope.emplace(unused_start, unused_end - unused_start);
#endif
  }""",
)

# (2k) flag-definitions.h: eager WASM compilation & no background WASM tier-up /
# cross-isolate NativeModule sharing on iOS W^X, so live WASM code stays RX.
change(
    "deps/v8/src/flags/flag-definitions.h",
    """DEFINE_BOOL(wasm_native_module_cache, true, "enable the native module cache")""",
    """DEFINE_BOOL(wasm_native_module_cache, !V8_HAS_IOS_WX_JIT_WRITE_PROTECT,
            "enable the native module cache")""",
)
change(
    "deps/v8/src/flags/flag-definitions.h",
    """DEFINE_BOOL(wasm_tier_up, true,
            "enable tier up to the optimizing compiler (requires --liftoff to "
            "have an effect)")""",
    """DEFINE_BOOL(wasm_tier_up, !V8_HAS_IOS_WX_JIT_WRITE_PROTECT,
            "enable tier up to the optimizing compiler (requires --liftoff to "
            "have an effect)")""",
)
change(
    "deps/v8/src/flags/flag-definitions.h",
    """DEFINE_BOOL(asm_wasm_lazy_compilation, true,
            "enable lazy compilation for asm.js translated to wasm (see "
            "--validate-asm)")
DEFINE_BOOL(wasm_lazy_compilation, true,
            "enable lazy compilation for all wasm modules")""",
    """DEFINE_BOOL(asm_wasm_lazy_compilation, !V8_HAS_IOS_WX_JIT_WRITE_PROTECT,
            "enable lazy compilation for asm.js translated to wasm (see "
            "--validate-asm)")
DEFINE_BOOL(wasm_lazy_compilation, !V8_HAS_IOS_WX_JIT_WRITE_PROTECT,
            "enable lazy compilation for all wasm modules")""",
)

# (2l) flags.cc: keep Maglev codegen/deopt on background threads, but build the
# final InstructionStream on the main thread so V8Worker never flips a live
# CODE_SPACE page to RW while the mutator thread is executing it.
change(
    "deps/v8/src/flags/flags.cc",
    """void FlagList::EnforceFlagImplications() {
  for (ImplicationProcessor proc; proc.EnforceImplications();) {""",
    """void FlagList::EnforceFlagImplications() {
#if V8_HAS_IOS_WX_JIT_WRITE_PROTECT && defined(V8_ENABLE_MAGLEV)
  v8_flags.maglev_build_code_on_background = false;
#endif
  for (ImplicationProcessor proc; proc.EnforceImplications();) {""",
)

# ---------------------------------------------------------------------------
# 3. libuv native RootHide cwd translation (replaces npm-only JS workaround)
# ---------------------------------------------------------------------------
# RootHide's vroot.h wrapper for posix_spawn_file_actions_addchdir_np passes
# `path` instead of `newpath`, causing ENOENT for both virtual (/var/mobile/...)
# and real (/rootfs/...) cwd paths. Map options->cwd once via jbroot_alloc() and
# call libSystem.B.dylib's raw addchdir_np directly so future RootHide fixes
# cannot cause double-translation.
change(
    "deps/uv/src/unix/process.c",
    """typedef struct uv__posix_spawn_fncs_tag {
  struct {
    int (*addchdir_np)(const posix_spawn_file_actions_t *, const char *);
  } file_actions;
} uv__posix_spawn_fncs_t;


static uv_once_t posix_spawn_init_once = UV_ONCE_INIT;
static uv__posix_spawn_fncs_t posix_spawn_fncs;
static int posix_spawn_can_use_setsid;


static void uv__spawn_init_posix_spawn_fncs(void) {
  /* Try to locate all non-portable functions at runtime */
  posix_spawn_fncs.file_actions.addchdir_np =
    dlsym(RTLD_DEFAULT, "posix_spawn_file_actions_addchdir_np");
}""",
    """typedef struct uv__posix_spawn_fncs_tag {
  struct {
    int (*addchdir_np)(const posix_spawn_file_actions_t *, const char *);
  } file_actions;
#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  const char* (*jbroot_alloc)(const char*);
#endif
} uv__posix_spawn_fncs_t;


static uv_once_t posix_spawn_init_once = UV_ONCE_INIT;
static uv__posix_spawn_fncs_t posix_spawn_fncs;
static int posix_spawn_can_use_setsid;


static void uv__spawn_init_posix_spawn_fncs(void) {
  /* Try to locate all non-portable functions at runtime */
#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  posix_spawn_fncs.jbroot_alloc = dlsym(RTLD_DEFAULT, "jbroot_alloc");
  if (posix_spawn_fncs.jbroot_alloc != NULL) {
    void* libsystem = dlopen("/usr/lib/libSystem.B.dylib",
                             RTLD_LAZY | RTLD_NOLOAD);
    if (libsystem != NULL) {
      posix_spawn_fncs.file_actions.addchdir_np =
        dlsym(libsystem, "posix_spawn_file_actions_addchdir_np");
    }
  }
  if (posix_spawn_fncs.file_actions.addchdir_np == NULL) {
    posix_spawn_fncs.jbroot_alloc = NULL;
    posix_spawn_fncs.file_actions.addchdir_np =
      dlsym(RTLD_DEFAULT, "posix_spawn_file_actions_addchdir_np");
  }
#else
  posix_spawn_fncs.file_actions.addchdir_np =
    dlsym(RTLD_DEFAULT, "posix_spawn_file_actions_addchdir_np");
#endif
}""",
)
change(
    "deps/uv/src/unix/process.c",
    """  /* Set the current working directory if requested */
  if (options->cwd != NULL) {
    if (posix_spawn_fncs->file_actions.addchdir_np == NULL) {
      err = ENOSYS;
      goto error;
    }

    err = posix_spawn_fncs->file_actions.addchdir_np(actions, options->cwd);
    if (err != 0)
      goto error;
  }""",
    """  /* Set the current working directory if requested */
  if (options->cwd != NULL) {
    if (posix_spawn_fncs->file_actions.addchdir_np == NULL) {
      err = ENOSYS;
      goto error;
    }

#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
    if (posix_spawn_fncs->jbroot_alloc != NULL) {
      int saved_errno = errno;
      const char* mapped_cwd = posix_spawn_fncs->jbroot_alloc(options->cwd);
      errno = saved_errno;
      if (mapped_cwd == NULL) {
        err = ENOMEM;
        goto error;
      }
      err = posix_spawn_fncs->file_actions.addchdir_np(actions, mapped_cwd);
      free((void*) mapped_cwd);
    } else {
      err = posix_spawn_fncs->file_actions.addchdir_np(actions, options->cwd);
    }
#else
    err = posix_spawn_fncs->file_actions.addchdir_np(actions, options->cwd);
#endif
    if (err != 0)
      goto error;
  }""",
)

# ---------------------------------------------------------------------------
# 4. Node std::filesystem RootHide path mapping (fs.rmSync & fs.cpSync)
# ---------------------------------------------------------------------------
# Apple's system libc++.1.dylib implements std::filesystem::* directly via raw
# syscalls that symredirect cannot intercept. Translate paths once at the
# std::filesystem boundary in src/node_file.cc so fs.rmSync and fs.cpSync work
# natively on RootHide virtual (/var/mobile/..., /tmp/...) and real (/rootfs/...)
# paths, and reverse-map back to virtual paths before uv_fs_* in CopyUtimes.
change(
    "src/node_file.cc",
    """#include <filesystem>""",
    """#include <filesystem>
#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
#include <cstdlib>
#include <dlfcn.h>
#endif""",
)
change(
    "src/node_file.cc",
    """static void RmSync(const FunctionCallbackInfo<Value>& args) {""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
static std::filesystem::path ToRootHideNativePath(
    const std::filesystem::path& path) {
  using AllocFn = const char* (*)(const char*);
  static AllocFn jbroot_alloc_fn =
      reinterpret_cast<AllocFn>(dlsym(RTLD_DEFAULT, "jbroot_alloc"));
  if (jbroot_alloc_fn == nullptr) return path;
  int saved_errno = errno;
  const char* mapped = jbroot_alloc_fn(path.c_str());
  errno = saved_errno;
  if (mapped == nullptr) return path;
  std::filesystem::path result(mapped);
  free(const_cast<char*>(mapped));
  return result;
}

static std::string ToRootHideVirtualPath(const std::filesystem::path& path) {
  using AllocFn = const char* (*)(const char*);
  static AllocFn rootfs_alloc_fn =
      reinterpret_cast<AllocFn>(dlsym(RTLD_DEFAULT, "rootfs_alloc"));
  std::string utf8 = ConvertPathToUTF8(path);
  if (rootfs_alloc_fn == nullptr) return utf8;
  int saved_errno = errno;
  const char* mapped = rootfs_alloc_fn(utf8.c_str());
  errno = saved_errno;
  if (mapped == nullptr) return utf8;
  std::string result(mapped);
  free(const_cast<char*>(mapped));
  return result;
}
#endif

static void RmSync(const FunctionCallbackInfo<Value>& args) {""",
)
change(
    "src/node_file.cc",
    """  auto file_path = path.ToPath();
  std::error_code error;
  auto file_status = std::filesystem::symlink_status(file_path, error);""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto file_path = ToRootHideNativePath(path.ToPath());
#else
  auto file_path = path.ToPath();
#endif
  std::error_code error;
  auto file_status = std::filesystem::symlink_status(file_path, error);""",
)
change(
    "src/node_file.cc",
    """  auto src_path = src.ToPath();

  BufferValue dest(isolate, args[1]);
  CHECK_NOT_NULL(*dest);
  ToNamespacedPath(env, &dest);
  THROW_IF_INSUFFICIENT_PERMISSIONS(
      env, permission::PermissionScope::kFileSystemWrite, dest.ToStringView());

  auto dest_path = dest.ToPath();
  bool dereference = args[2]->IsTrue();""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto src_path = ToRootHideNativePath(src.ToPath());
#else
  auto src_path = src.ToPath();
#endif

  BufferValue dest(isolate, args[1]);
  CHECK_NOT_NULL(*dest);
  ToNamespacedPath(env, &dest);
  THROW_IF_INSUFFICIENT_PERMISSIONS(
      env, permission::PermissionScope::kFileSystemWrite, dest.ToStringView());

#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto dest_path = ToRootHideNativePath(dest.ToPath());
#else
  auto dest_path = dest.ToPath();
#endif
  bool dereference = args[2]->IsTrue();""",
)
change(
    "src/node_file.cc",
    """  auto src_path_str = ConvertPathToUTF8(src);
  int result = uv_fs_stat(nullptr, &req, src_path_str.c_str(), nullptr);""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto src_path_str = ToRootHideVirtualPath(src);
#else
  auto src_path_str = ConvertPathToUTF8(src);
#endif
  int result = uv_fs_stat(nullptr, &req, src_path_str.c_str(), nullptr);""",
)
change(
    "src/node_file.cc",
    """  auto dest_file_path_str = ConvertPathToUTF8(dest);
  int utime_result = uv_fs_utime(nullptr,""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto dest_file_path_str = ToRootHideVirtualPath(dest);
#else
  auto dest_file_path_str = ConvertPathToUTF8(dest);
#endif
  int utime_result = uv_fs_utime(nullptr,""",
)
change(
    "src/node_file.cc",
    """  auto src_path = src.ToPath();
  auto dest_path = dest.ToPath();

  std::error_code error;

  if (!std::filesystem::remove(dest_path, error)) {""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto src_path = ToRootHideNativePath(src.ToPath());
  auto dest_path = ToRootHideNativePath(dest.ToPath());
#else
  auto src_path = src.ToPath();
  auto dest_path = dest.ToPath();
#endif

  std::error_code error;

  if (!std::filesystem::remove(dest_path, error)) {""",
)
change(
    "src/node_file.cc",
    """  auto src_path = src.ToPath();
  auto dest_path = dest.ToPath();

  std::error_code error;
  const bool dest_existed = std::filesystem::exists(dest_path, error);""",
    """#if defined(__APPLE__) && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
  auto src_path = ToRootHideNativePath(src.ToPath());
  auto dest_path = ToRootHideNativePath(dest.ToPath());
#else
  auto src_path = src.ToPath();
  auto dest_path = dest.ToPath();
#endif

  std::error_code error;
  const bool dest_existed = std::filesystem::exists(dest_path, error);""",
)
