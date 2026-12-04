# Builds the layer the way scripts\play-nvidia.ps1 expects it (the diag profile with diagnostics: the F1 menu,
# the F3 panel and several NVIDIA settings are diagnostics switches).
#   scripts\build-nvidia.ps1            with DLSS when nvidia-sdk\DLSS is there (Get-NVIDIA-DLSS.cmd fetches it),
#                                       without it otherwise
#   scripts\build-nvidia.ps1 -NoDlss    without DLSS even then
#   scripts\build-nvidia.ps1 -DlssSdk <your checkout of github.com/NVIDIA/DLSS>
# A build with DLSS links NVIDIA's loader library: it is for your own use, not for passing on.
param(
    [string]$DlssSdk,
    [switch]$NoDlss
)
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $DlssSdk) { $DlssSdk = Join-Path $root 'nvidia-sdk\DLSS' }
# mimalloc is the process allocator: with the system heap a quarter of the submitting thread's running time was
# in the heap (profile of 2026-11-27), and the same view took 95 ms a frame against 78 with it.
$features = 'diagnostics,mimalloc'
if (-not $NoDlss -and (Test-Path (Join-Path $DlssSdk 'lib\Windows_x86_64\x64\nvsdk_ngx_d.lib'))) {
    $env:LEONIDA_DLSS_SDK = (Resolve-Path $DlssSdk).Path
    $features = 'diagnostics,dlss,mimalloc'
    Write-Host "Building with DLSS (SDK: $env:LEONIDA_DLSS_SDK)"
} else {
    Write-Host 'Building without DLSS (Get-NVIDIA-DLSS.cmd fetches its files; without them the picture is stretched to the screen)'
}
# Players hit "The term 'cargo' is not recognized" (issue 3117): Rust missing, or installed from a window opened before
# rustup changed PATH. Take rustup's own folder when PATH does not have it yet, and say what to install otherwise.
# rustup puts cargo in %CARGO_HOME%\bin when CARGO_HOME is set, in %USERPROFILE%\.cargo\bin otherwise.
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    $homes = @($env:CARGO_HOME, $(if ($env:USERPROFILE) { Join-Path $env:USERPROFILE '.cargo' })) | Where-Object { $_ }
    $cargoBin = $homes | ForEach-Object { Join-Path $_ 'bin' } | Where-Object { Test-Path (Join-Path $_ 'cargo.exe') } |
        Select-Object -First 1
    if ($cargoBin) {
        $env:PATH = "$cargoBin;$env:PATH"
    } else {
        Write-Host 'cargo was not found: Rust is probably not installed. Install it from https://rustup.rs with the default options, then start again (the README lists what else the build needs).'
        exit 9009
    }
}
# cargo builds for the host of the toolchain rustup picks, and rust-toolchain.toml installs the msvc target without
# selecting it: with a GNU Rust (rustup's default host x86_64-pc-windows-gnu) leonida.exe came out a GNU build, about
# 122 MB against 21, without the exports Direct3D 12 reads for the D3D12 folder (apps\leonida\build.rs gives them to the
# msvc linker only), and at 75-85 ms a frame on an RTX 3090. There the msvc target is built, and its exe and pdb are
# copied to target\diag, where play-nvidia.ps1, play-d3d12.ps1 and the launcher take it (beside the D3D12 folder).
# rustc is asked here, in the d3d12 folder, so rust-toolchain.toml picks its toolchain as it does cargo's; when rustc
# cannot say, the build is the plain one.
$msvc = 'x86_64-pc-windows-msvc'
$targetArgs = @()
Push-Location $root
try {
    $rustHost = $null
    try {
        $info = & rustc -vV
        if ($LASTEXITCODE -eq 0) {
            foreach ($line in @($info)) { if ($line -match '^host: (\S+)') { $rustHost = $Matches[1]; break } }
        }
    } catch {}
    if ($rustHost -and $rustHost -notlike '*-pc-windows-msvc') {
        # The target's standard library is in the toolchain's sysroot once it is installed; without it cargo stops at
        # "can't find crate for `core`". A sysroot rustc does not give is left to cargo.
        $sysroot = $null
        try {
            $sysroot = @(& rustc --print sysroot)[0]
            if ($LASTEXITCODE -ne 0) { $sysroot = $null }
        } catch {}
        $core = if ($sysroot) {
            Get-ChildItem -LiteralPath (Join-Path $sysroot "lib\rustlib\$msvc\lib") -Filter 'libcore-*.rlib' -ErrorAction SilentlyContinue
        }
        if ($sysroot -and -not $core) {
            Write-Host "Rust's $msvc target is not installed (this Rust builds for $rustHost). In $root, run: rustup target add $msvc"
            exit 1
        }
        Write-Host "This Rust builds for $rustHost, not MSVC: building the $msvc target, then copying leonida.exe to target\diag"
        $targetArgs = @('--target', $msvc)
    }
    cargo build --locked --profile diag -p leonida --features $features @targetArgs
} finally { Pop-Location }
if ($LASTEXITCODE -eq 0 -and $targetArgs) {
    $from = Join-Path $root "target\$msvc\diag"
    $to = Join-Path $root 'target\diag'
    try {
        New-Item -ItemType Directory -Force -Path $to -ErrorAction Stop | Out-Null
        Copy-Item -LiteralPath (Join-Path $from 'leonida.exe') -Destination $to -Force -ErrorAction Stop
        # Dated now: play-nvidia.ps1 refreshes leonida_sm.exe only from a newer leonida.exe, and a build cargo found up
        # to date keeps the date it was made, which can be older than the GNU build it replaces.
        (Get-Item -LiteralPath (Join-Path $to 'leonida.exe')).LastWriteTime = Get-Date
        $pdb = Join-Path $from 'leonida.pdb'
        if (Test-Path -LiteralPath $pdb) { Copy-Item -LiteralPath $pdb -Destination $to -Force -ErrorAction Stop }
    } catch {
        Write-Host "The $msvc build was not copied to ${to}: $($_.Exception.Message)"
        exit 1
    }
}
if ($LASTEXITCODE -eq 0) { Set-Content -Path (Join-Path $root 'target\diag\built-with.txt') -Value $features -Encoding ascii }
if ($LASTEXITCODE -eq 0) { Write-Host "Built: $(Join-Path $root 'target\diag\leonida.exe'). Next: scripts\play-nvidia.ps1 -Exe <your copy's executable>" }
exit $LASTEXITCODE
