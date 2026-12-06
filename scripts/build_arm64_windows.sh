#!/bin/bash
# Cross-compile mandy/Leonida for ARM64 Windows (aarch64-pc-windows-msvc)
# Run this on a Linux x86_64 machine with the required toolchain.
#
# Prerequisites:
#   - clang, lld, llvm-rc, llvm-lib, llvm-mt (LLVM 19+)
#   - xwin (https://github.com/Jake-Shadle/xwin) for Windows SDK
#   - CMake 3.24+, Ninja
#   - Rust with aarch64-pc-windows-msvc target (rustup target add aarch64-pc-windows-msvc)
#   - Python 3.12+
#
# Usage:
#   ./scripts/build_arm64_windows.sh [--xwin-dir DIR] [--out DIR] [--jobs N]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
RUNTIME_DIR="${REPO_ROOT}/runtime"
D3D12_DIR="${REPO_ROOT}/d3d12"

XWIN_DIR="${HOME}/.local/share/xwin-sdk-arm64"
OUT_DIR="${REPO_ROOT}/build/arm64-windows"
JOBS="$(nproc)"

while [[ $# -gt 0 ]]; do
    case $1 in
        --xwin-dir)
            XWIN_DIR="$2"
            shift 2
            ;;
        --out)
            OUT_DIR="$2"
            shift 2
            ;;
        --jobs)
            JOBS="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

echo "=== ARM64 Windows Cross-Compilation Build ==="
echo "Repo root:     ${REPO_ROOT}"
echo "xwin SDK:      ${XWIN_DIR}"
echo "Output dir:    ${OUT_DIR}"
echo "Jobs:          ${JOBS}"
echo "PATH:          ${PATH}"
echo "PWD:           $(pwd)"

# Verify xwin SDK exists
echo "Checking xwin SDK at: ${XWIN_DIR}"
if [[ ! -d "${XWIN_DIR}/VC/Tools/MSVC" ]] || [[ ! -d "${XWIN_DIR}/Windows Kits" ]]; then
    echo "ERROR: xwin SDK not found at ${XWIN_DIR}"
    echo "Contents of ${XWIN_DIR}:"
    ls -la "${XWIN_DIR}" 2>&1 || echo "Directory doesn't exist"
    exit 1
fi
echo "xwin SDK found"

# Verify LLVM tools (try common locations)
for tool in clang-cl lld-link llvm-rc llvm-lib llvm-mt; do
  if ! command -v "${tool}" &>/dev/null; then
    # Try /usr/lib/llvm-*/bin
    for d in /usr/lib/llvm-*/bin; do
      if [[ -x "${d}/${tool}" ]]; then
        export PATH="${d}:${PATH}"
        break
      fi
    done
    if ! command -v "${tool}" &>/dev/null; then
      echo "ERROR: ${tool} not found in PATH"
      echo "Searched: /usr/bin, /usr/lib/llvm-*/bin"
      exit 1
    fi
  fi
done

# Verify Rust target (optional check - may not have rustup in PATH)
if command -v rustup &>/dev/null; then
  if ! rustup target list --installed | grep -q "aarch64-pc-windows-msvc"; then
    echo "WARNING: aarch64-pc-windows-msvc target may not be installed"
    echo "Attempting to continue anyway..."
  fi
else
  echo "rustup not found in PATH, skipping target check"
fi

# Make OUT_DIR absolute
if [[ ! "${OUT_DIR}" = /* ]]; then
  OUT_DIR="${REPO_ROOT}/${OUT_DIR}"
fi
mkdir -p "${OUT_DIR}"

# Ensure Rust target is installed
echo "=== Checking Rust setup ==="
echo "rustc: $(rustc --version 2>&1)"
echo "cargo: $(cargo --version 2>&1)"
RUSTUP_BIN="$(command -v rustup || find / -name rustup -type f 2>/dev/null | head -1)"
echo "rustup: ${RUSTUP_BIN}"
if [[ -n "${RUSTUP_BIN}" ]]; then
  echo "Setting up Rust toolchain..."
  "${RUSTUP_BIN}" default stable 2>&1 || true
  "${RUSTUP_BIN}" target add aarch64-pc-windows-msvc 2>&1 || true
  echo "Installed targets:"
  "${RUSTUP_BIN}" target list --installed 2>&1 | grep aarch64 || echo "NO AARCH64 TARGETS FOUND"
  # Verify the target's sysroot exists
  RUST_SYSROOT="$("${RUSTUP_BIN}" --print sysroot 2>/dev/null)"
  echo "Rust sysroot: ${RUST_SYSROOT}"
  ls "${RUST_SYSROOT}/lib/rustlib/aarch64-pc-windows-msvc" 2>&1 | head -3 || echo "TARGET SYSROOT NOT FOUND"
else
  echo "ERROR: rustup not found"
fi

# Build Rust crates first (they produce .lib files needed by CMake)
echo "=== Building Rust crates (d3d12/) ==="
cd "${D3D12_DIR}"
XWIN_DIR="${XWIN_DIR}" \
CC="clang-cl" \
CXX="clang-cl" \
AR="llvm-lib" \
LINK="lld-link" \
CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_LINKER="lld-link" \
CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_AR="llvm-lib" \
RUSTFLAGS="-C link-arg=/winsysroot:${XWIN_DIR} -C linker=lld-link" \
cargo build --release --target aarch64-pc-windows-msvc --workspace --exclude xtask --jobs "${JOBS}" 2>&1 | tee "${OUT_DIR}/rust-build.log"

# Copy the built .lib files to where CMake expects them
# The CMake build looks for them in the target directory
RUST_TARGET_DIR="${D3D12_DIR}/target/aarch64-pc-windows-msvc/release"
if [[ -d "${RUST_TARGET_DIR}" ]]; then
    echo "Rust build successful, libraries at ${RUST_TARGET_DIR}"
else
    echo "ERROR: Rust build failed or target directory not found"
    exit 1
fi

# Build C++ runtime with CMake
echo "=== Building C++ runtime (gta6rt) ==="
RUNTIME_BUILD_DIR="${OUT_DIR}/runtime"
mkdir -p "${RUNTIME_BUILD_DIR}"
cd "${RUNTIME_BUILD_DIR}"

cmake -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="${RUNTIME_DIR}/cmake/clang-cl-xwin-arm64.cmake" \
    -DXWIN_DIR="${XWIN_DIR}" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DLEONIDA_BUILD_WINDOWS_RUNTIME=ON \
    -DLEONIDA_XMA2_DECODER_LIB="${RUST_TARGET_DIR}/leonida_xma2_decoder.lib" \
    -DLEONIDA_OPUS_DECODER_LIB="${RUST_TARGET_DIR}/leonida_opus_decoder.lib" \
    "${RUNTIME_DIR}" 2>&1 | tee "${OUT_DIR}/cmake-configure.log"

cmake --build . --parallel "${JOBS}" 2>&1 | tee "${OUT_DIR}/cmake-build.log"

# Verify the output
echo "=== Build Output ==="
find "${RUNTIME_BUILD_DIR}" -name "*.exe" -o -name "*.dll" -o -name "*.lib" | head -20

echo "=== Done ==="
echo "ARM64 Windows PE files in: ${RUNTIME_BUILD_DIR}"
echo "To run on Android, copy these to your device and use Wine + Box64"
