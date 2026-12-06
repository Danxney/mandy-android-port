#!/bin/bash
set +e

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

echo "=== Step 1: Rust target install ==="
rustup default stable 2>&1 || true
rustup target add aarch64-pc-windows-msvc 2>&1 || true
export RUSTUP_TOOLCHAIN=stable
export CARGO_HOME="${HOME}/.cargo"
export RUSTUP_HOME="${HOME}/.rustup"

echo "=== Step 2: Rust build ==="
cd "${D3D12_DIR}"
# Find MSVC and SDK versions in xwin SDK
MSVC_DIR=$(ls -d "${XWIN_DIR}/VC/Tools/MSVC"/*/ 2>/dev/null | head -1)
SDK_VERSION=$(ls "${XWIN_DIR}/Windows Kits/10/Include/" 2>/dev/null | head -1)

INCLUDE_FLAGS="/winsysroot:${XWIN_DIR}"
if [[ -n "${MSVC_DIR}" ]]; then
  INCLUDE_FLAGS="${INCLUDE_FLAGS} /I${MSVC_DIR}include"
fi
if [[ -n "${SDK_VERSION}" ]]; then
  INCLUDE_FLAGS="${INCLUDE_FLAGS} /I${XWIN_DIR}/Windows Kits/10/Include/${SDK_VERSION}/ucrt"
  INCLUDE_FLAGS="${INCLUDE_FLAGS} /I${XWIN_DIR}/Windows Kits/10/Include/${SDK_VERSION}/um"
  INCLUDE_FLAGS="${INCLUDE_FLAGS} /I${XWIN_DIR}/Windows Kits/10/Include/${SDK_VERSION}/shared"
fi

XWIN_DIR="${XWIN_DIR}" \
CC="clang" CXX="clang++" AR="llvm-lib" LINK="lld-link" \
CC_PREFER_CLANG_CL_OVER_MSVC="0" \
CC_aarch64_pc_windows_msvc="clang" \
CFLAGS="--target=aarch64-pc-windows-msvc -fuse-ld=lld -isystem ${XWIN_DIR}/VC/Tools/MSVC/$(ls ${XWIN_DIR}/VC/Tools/MSVC/ | head -1)/include -isystem ${XWIN_DIR}/Windows Kits/10/Include/$(ls ${XWIN_DIR}/Windows Kits/10/Include/ | head -1)/ucrt -isystem ${XWIN_DIR}/Windows Kits/10/Include/$(ls ${XWIN_DIR}/Windows Kits/10/Include/ | head -1)/um -isystem ${XWIN_DIR}/Windows Kits/10/Include/$(ls ${XWIN_DIR}/Windows Kits/10/Include/ | head -1)/shared" \
CFLAGS_aarch64_pc_windows_msvc="--target=aarch64-pc-windows-msvc -fuse-ld=lld -isystem ${XWIN_DIR}/VC/Tools/MSVC/$(ls ${XWIN_DIR}/VC/Tools/MSVC/ | head -1)/include -isystem ${XWIN_DIR}/Windows Kits/10/Include/$(ls ${XWIN_DIR}/Windows Kits/10/Include/ | head -1)/ucrt -isystem ${XWIN_DIR}/Windows Kits/10/Include/$(ls ${XWIN_DIR}/Windows Kits/10/Include/ | head -1)/um -isystem ${XWIN_DIR}/Windows Kits/10/Include/$(ls ${XWIN_DIR}/Windows Kits/10/Include/ | head -1)/shared" \
CXXFLAGS="--target=aarch64-pc-windows-msvc -fuse-ld=lld" \
CXXFLAGS_aarch64_pc_windows_msvc="--target=aarch64-pc-windows-msvc -fuse-ld=lld" \
ARFLAGS="" \
CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_LINKER="lld-link" \
CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_AR="llvm-lib" \
RUSTFLAGS="-C link-arg=/winsysroot:${XWIN_DIR} -C linker=lld-link" \
cargo +stable build --release --target aarch64-pc-windows-msvc --workspace --exclude xtask --jobs "${JOBS}" 2>&1 | tee "${OUT_DIR}/rust-build.log"
RUST_EXIT=${PIPESTATUS[0]}
echo "Rust build exit code: ${RUST_EXIT}"

if [[ ${RUST_EXIT} -ne 0 ]]; then
  echo "RUST BUILD FAILED - showing last 30 lines:"
  tail -30 "${OUT_DIR}/rust-build.log"
  exit 1
fi

RUST_TARGET_DIR="${D3D12_DIR}/target/aarch64-pc-windows-msvc/release"
if [[ ! -d "${RUST_TARGET_DIR}" ]]; then
  echo "ERROR: Rust target dir not found"
  exit 1
fi

echo "=== Step 3: CMake configure ==="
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
CMAKE_EXIT=${PIPESTATUS[0]}
echo "CMake configure exit code: ${CMAKE_EXIT}"

if [[ ${CMAKE_EXIT} -ne 0 ]]; then
  echo "CMAKE CONFIGURE FAILED - showing last 30 lines:"
  tail -30 "${OUT_DIR}/cmake-configure.log"
  exit 1
fi

echo "=== Step 4: CMake build ==="
cmake --build . --parallel "${JOBS}" 2>&1 | tee "${OUT_DIR}/cmake-build.log"
BUILD_EXIT=${PIPESTATUS[0]}
echo "CMake build exit code: ${BUILD_EXIT}"

if [[ ${BUILD_EXIT} -ne 0 ]]; then
  echo "CMAKE BUILD FAILED - showing last 30 lines:"
  tail -30 "${OUT_DIR}/cmake-build.log"
  exit 1
fi

echo "=== Build Output ==="
find "${RUNTIME_BUILD_DIR}" -name "*.exe" -o -name "*.dll" | head -20
echo "=== Done ==="
