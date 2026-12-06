#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
RUNTIME_DIR="${REPO_ROOT}/runtime"
D3D12_DIR="${REPO_ROOT}/d3d12"

XWIN_DIR="${HOME}/.local/share/xwin-sdk-arm64"
OUT_DIR="${REPO_ROOT}/build/arm64-windows"
JOBS="$(nproc)"

while [[ $# -gt 0 ]]; do
  case $1 in
    --xwin-dir) XWIN_DIR="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --jobs) JOBS="$2"; shift 2 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

mkdir -p "${OUT_DIR}"

echo "=== Building Rust crates ==="
cd "${D3D12_DIR}"
rustup default stable 2>&1 || true
rustup target add aarch64-pc-windows-msvc 2>&1 || true
XWIN_DIR="${XWIN_DIR}" \
CC="clang-cl" CXX="clang-cl" AR="llvm-lib" LINK="lld-link" \
CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_LINKER="lld-link" \
CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_AR="llvm-lib" \
RUSTFLAGS="-C link-arg=/winsysroot:${XWIN_DIR} -C linker=lld-link" \
cargo build --release --target aarch64-pc-windows-msvc --workspace --exclude xtask --jobs "${JOBS}" 2>&1 | tee "${OUT_DIR}/rust-build.log"

RUST_TARGET_DIR="${D3D12_DIR}/target/aarch64-pc-windows-msvc/release"
if [[ ! -d "${RUST_TARGET_DIR}" ]]; then
  echo "ERROR: Rust build failed"
  exit 1
fi

echo "=== Building C++ runtime ==="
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

echo "=== Build Output ==="
find "${RUNTIME_BUILD_DIR}" -name "*.exe" -o -name "*.dll" | head -20
echo "=== Done ==="
