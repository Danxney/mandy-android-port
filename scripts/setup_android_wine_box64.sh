#!/bin/bash
# Set up Wine + Box64 on Android for running ARM64 Windows PE files
# Run this on the Android device (via Termux, Termux-proot, or adb shell)
#
# This script installs:
#   - Wine (ARM64) for Windows API translation
#   - Box64 (ARM64) for x86_64 JIT emulation (for the game code)
#   - Required dependencies
#
# Note: Requires root or Termux-proot environment with proot-distro

set -euo pipefail

echo "=== Setting up Wine + Box64 on Android ==="

# Check if we're in Termux
if [[ -z "${TERMUX_VERSION:-}" ]] && [[ ! -d "/data/data/com.termux" ]]; then
    echo "WARNING: Not running in Termux. This script is designed for Termux/Termux-proot."
    echo "You can install Termux from F-Droid or GitHub, then run this inside Termux."
    echo "For non-Termux environments, you'll need to adapt the package manager commands."
fi

# Install base packages
echo "=== Installing base packages ==="
pkg update -y
pkg install -y \
    proot-distro \
    git \
    wget \
    curl \
    tar \
    xz-utils \
    mesa \
    vulkan-tools \
    vulkan-loader-android \
    virglrenderer-android \
    pulseaudio \
    x11-repo \
    tur-repo

# Install Box64 (for x86_64 emulation)
echo "=== Installing Box64 ==="
if ! command -v box64 &>/dev/null; then
    # Box64 for ARM64 - use home directory since /tmp may have permission issues
    BOX64_DIR="$HOME/box64-build"
    rm -rf "$BOX64_DIR"
    git clone --depth 1 https://github.com/ptitSeb/box64.git "$BOX64_DIR"
    cd "$BOX64_DIR"
    mkdir -p build && cd build
    cmake .. -DARM_DYNAREC=ON -DCMAKE_BUILD_TYPE=RelWithDebInfo
    make -j$(nproc)
    make install
    cd "$HOME" && rm -rf "$BOX64_DIR"
fi

# Install Wine (ARM64)
echo "=== Installing Wine ==="
# Use the Wine from tur-repo (ARM64 build)
pkg install -y wine

# Verify Wine works
echo "=== Verifying Wine ==="
WINEARCH=win64 WINEPREFIX=~/.wine64 wine wineboot --init 2>&1 | tail -10

# Set up Box64 + Wine integration
echo "=== Configuring Box64 + Wine ==="
# Box64 needs to be registered as a binfmt handler for x86_64 binaries
# This allows Wine to run x86_64 Windows apps through Box64
if [[ -f /proc/sys/fs/binfmt_misc/register ]]; then
    echo ':x86_64:M::\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3e\x00:\xff\xff\xff\xff\xff\xfe\xfe\x00\xff\xff\xff\xff\xff\xff\xff\xff:/usr/local/bin/box64:' | sudo tee /proc/sys/fs/binfmt_misc/register 2>/dev/null || true
fi

# Create a launch script for gta6rt
cat > ~/run_gta6rt.sh << 'EOF'
#!/bin/bash
# Launch gta6rt (ARM64 Windows PE) under Wine + Box64 on Android

export WINEARCH=win64
export WINEPREFIX=~/.wine64
export BOX64_LOG=1
export BOX64_DYNAREC_LOG=0

# GPU/Vulkan configuration for Android
export VK_ICD_FILENAMES=/system/lib64/vulkan/libvulkan_adreno.so:/system/lib64/vulkan/libvulkan_mali.so
export MESA_LOADER_DRIVER_OVERRIDE=kgsl  # For Adreno
# export MESA_LOADER_DRIVER_OVERRIDE=panfrost  # For Mali

# Wine configuration
export WINEDEBUG=-all
export DXVK_LOG_LEVEL=none
export VKD3D_CONFIG=dxr11

# Game paths (adjust as needed)
GAME_DIR="${1:-/sdcard/Games/GTA6}"
GTA6RT_EXE="${2:-gta6rt.exe}"

if [[ ! -f "${GAME_DIR}/${GTA6RT_EXE}" ]]; then
    echo "ERROR: ${GTA6RT_EXE} not found in ${GAME_DIR}"
    echo "Usage: $0 [game_dir] [gta6rt.exe]"
    exit 1
fi

cd "${GAME_DIR}"
echo "Starting ${GTA6RT_EXE} via Wine + Box64..."
exec wine "${GTA6RT_EXE}" "$@"
EOF
chmod +x ~/run_gta6rt.sh

echo "=== Setup Complete ==="
echo ""
echo "To run gta6rt on Android:"
echo "  1. Copy your ARM64 Windows build (gta6rt.exe, *.dll, shims) to a folder on the device"
echo "  2. Copy your game files (extracted by make_game.py) to the same folder"
echo "  3. Run: ~/run_gta6rt.sh /path/to/game/folder gta6rt.exe"
echo ""
echo "Notes:"
echo "  - Requires Vulkan driver (Adreno/Mali) with VK_KHR_timeline_semaphore"
echo "  - Box64 JIT needs PROT_EXEC memory (works on Android 10+)"
echo "  - First run will be slow (shader compilation + Box64 warmup)"
echo "  - Check ~/run_gta6rt.sh for GPU driver overrides (Adreno vs Mali)"
