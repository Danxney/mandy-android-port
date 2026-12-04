# Android Port: Running GTA VI (Xbox) on ARM64 Android

## Overview

This document describes the architecture and build process for running the Leonida/Mandy GTA VI port on ARM64 Android devices.

**Strategy:** Cross-compile the runtime (`gta6rt`) to **ARM64 Windows PE**, then run it under **Wine + Box64** on Android.

- **ARM64 Windows PE**: The runtime, shims, and audio decoders are native ARM64 Windows binaries.
- **Wine (ARM64)**: Translates Windows API calls to Linux/Android syscalls.
- **Box64**: JIT-translates the game's **x86_64 code** (the actual game executable/DLLs) to ARM64 at runtime.
- **Vulkan**: The D3D12→Vulkan translation layer runs natively on Android's Vulkan driver (Adreno/Mali).

```
┌─────────────────────────────────────────────────────────────────┐
│                      Android (ARM64 Linux)                      │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │  Wine (ARM64)                                             │  │
│  │  ┌─────────────────────────────────────────────────────┐  │  │
│  │  │  gta6rt.exe (ARM64 Windows PE)                      │  │  │
│  │  │  • PE loader, import shims, XAM/XTaskQueue/XAudio   │  │  │
│  │  │  • D3D12→Vulkan translation (native ARM64 Vulkan)   │  │  │
│  │  │  • Audio decoders (XMA2, Opus)                      │  │  │
│  │  └─────────────────────────────────────────────────────┘  │  │
│  │  ┌─────────────────────────────────────────────────────┐  │  │
│  │  │  Box64 (x86_64 → ARM64 JIT)                         │  │  │
│  │  │  • Game EXE/DLLs (x86_64) → translated at runtime   │  │  │
│  │  └─────────────────────────────────────────────────────┘  │  │
│  └───────────────────────────────────────────────────────────┘  │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │  Android Vulkan Driver (Adreno / Mali / Turnip / PanVK)   │  │
│  └───────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
```

## Build Process

### 1. Prerequisites (on Linux x86_64 build machine)

```bash
# LLVM/Clang 19+ with Windows targets
sudo apt install clang-19 lld-19 llvm-19

# xwin for Windows SDK
cargo install xwin

# Fetch ARM64 Windows SDK
xwin --accept-license --sdk-version 10.0.26100 --arch arm64 \
     splat --use-winsysroot-style --preserve-ms-arch-notation \
     --output ~/.local/share/xwin-sdk-arm64

# Rust with ARM64 Windows target
rustup target add aarch64-pc-windows-msvc

# CMake, Ninja, Python 3.12+
sudo apt install cmake ninja-build python3
```

### 2. Build Everything

```bash
# From the repo root
./scripts/build_arm64_windows.sh \
    --xwin-dir ~/.local/share/xwin-sdk-arm64 \
    --out build/arm64-windows \
    --jobs $(nproc)
```

This produces:
```
build/arm64-windows/runtime/
├── gta6rt.exe              # Main runtime (ARM64 PE)
├── gta6rt_tls_host.dll     # TLS anchor DLL
├── bcpack_history_train.exe
├── *.lib                   # Static libraries
└── test/*.exe              # Test binaries
```

The Rust crates in `d3d12/` are built to `d3d12/target/aarch64-pc-windows-msvc/release/` as `.lib` files and linked by CMake.

### 3. Deploy to Android

```bash
# On the Android device (via Termux/adb)
adb push build/arm64-windows/runtime /sdcard/Leonida/
# Also push your game files (extracted by make_game.py)
adb push ~/Leonida/game /sdcard/Leonida/game
```

### 4. Run on Android

```bash
# On Android (Termux)
./scripts/setup_android_wine_box64.sh  # One-time setup
~/run_gta6rt.sh /sdcard/Leonida gta6rt.exe
```

## Architecture Details

### CMake Changes (`runtime/CMakeLists.txt`)

- ARM64 Windows recognized as valid 64-bit target (`CMAKE_SYSTEM_PROCESSOR=ARM64`)
- Compiler flags: `/arch:ARMv8.2-A` (MSVC) / `-march=armv8.2-a+fp16+simd` (Clang)
- Rust targets: `aarch64-pc-windows-msvc` for `xma_decoder` and `opus_decoder`
- Library paths: `um/arm64` instead of `um/x64`
- Base address: `0x18000000000` (ARM64 Windows default) instead of `0x10000000000`

### New Toolchain File

`runtime/cmake/clang-cl-xwin-arm64.cmake` - Cross-compilation toolchain for ARM64 Windows using clang-cl + lld-link + xwin SDK.

### Rust Configuration

`d3d12/.cargo/config.toml` - Target configuration for `aarch64-pc-windows-msvc` with `lld-link` linker.

### Vulkan Backend

The existing `runtime/src/vulkan_backend.h` implementation is **architecture-agnostic** - it uses Vulkan API directly and compiles for ARM64 without changes. The D3D12→Vulkan translation works the same on Adreno/Mali as on desktop AMD/NVIDIA.

### What Works Today

| Component | Status |
|-----------|--------|
| C++ runtime (gta6rt) | ✅ Cross-compiles for ARM64 Windows |
| Rust audio decoders | ✅ Cross-compiles for ARM64 Windows |
| D3D12→Vulkan layer | ✅ Architecture-neutral, works on ARM64 Vulkan |
| PE loader / import shims | ✅ ARM64 Windows PE |
| Box64 x86_64 JIT | ✅ Runs on Android ARM64 |
| Wine ARM64 | ✅ Available in Termux tur-repo |

### Known Gaps

1. **NEON optimizations**: AVX2 code paths in `bcpack.rs`, `descriptor/host.rs` have scalar fallbacks but no NEON intrinsics yet. Performance will be lower.
2. **Shader compiler**: `tools/rdna2spirv.py` needs `llvm-mc` for ARM64 (available in LLVM 19+).
3. **Game files**: Requires your own GTA VI Xbox Series copy (XVC container).
4. **Testing**: No Android CI; validation is manual.

## Requirements for Playable Performance

- **Device**: Snapdragon 8 Gen 2+ (Adreno 740+) or equivalent Mali (Immortalis-G720+)
- **Vulkan**: 1.3+ with `VK_KHR_timeline_semaphore`, `VK_KHR_synchronization2`, `VK_EXT_mesh_shader`
- **RAM**: 12 GB+ recommended (game + translation caches + Box64 JIT)
- **Storage**: 50 GB+ for game files + shader caches
- **Android**: 12+ (for `mmap(PROT_EXEC)` needed by Box64)

## Troubleshooting

### "llvm-mc not found" during shader compilation
```bash
# Install LLVM with AMDGPU target
sudo apt install llvm-19 llvm-19-tools
export LLVM_MC=/usr/lib/llvm-19/bin/llvm-mc
```

### "Vulkan driver not found" on Android
```bash
# Check available drivers
vulkaninfo --summary
# Set explicit ICD
export VK_ICD_FILENAMES=/system/lib64/vulkan/libvulkan_adreno.so
```

### Box64 crashes / "exec format error"
- Ensure Box64 is built with `ARM_DYNAREC=ON`
- Check `mmap(PROT_EXEC)` works: `cat /proc/sys/vm/mmap_min_addr` (should be 0 or low)
- Android 10+ required for JIT

### Wine fails to start
```bash
# Reset wineprefix
rm -rf ~/.wine64
WINEARCH=win64 WINEPREFIX=~/.wine64 wine wineboot --init
```

## Future Work

1. **Native ARM64 Vulkan backend**: Already works, but test on Adreno/Mali
2. **NEON SIMD**: Port AVX2 hot paths to NEON (bcpack, descriptor tracking)
3. **Static recompiler**: Complete `tools/x64_recomp.py` to AOT-translate game code (removes Box64 dependency)
4. **Android APK packaging**: Bundle Wine + Box64 + runtime into a single APK
5. **MoltenVK fallback**: For potential iOS port (not Android)

## References

- [Box64 on Android](https://github.com/ptitSeb/box64/blob/master/docs/ANDROID.md)
- [Wine on Android (Termux)](https://github.com/termux/termux-packages/wiki/Wine)
- [xwin - Windows SDK from Linux](https://github.com/Jake-Shadle/xwin)
- [Leonida Vulkan backend design](d3d12_vulkan.md)
- [Mobile/ARM64 port notes](mobile.md)
