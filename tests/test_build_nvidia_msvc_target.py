"""build-nvidia.ps1 builds leonida.exe for x86_64-pc-windows-msvc when Rust's host is not MSVC.

A plain `cargo build` makes an executable for the host of the toolchain rustup picks, and d3d12/rust-toolchain.toml
installs the msvc target without selecting it. With a GNU Rust (rustup's default host x86_64-pc-windows-gnu) that was a
GNU leonida.exe: about 122 MB against 21, without the D3D12SDKVersion and D3D12SDKPath exports (apps/leonida/build.rs
gives them to the msvc linker only), at 75-85 ms a frame on an RTX 3090. The msvc target's exe goes to target/diag,
where play-nvidia.ps1, play-d3d12.ps1 and the launcher take it. When the toolchain lacks that target's standard library,
the script stops with the rustup command that adds it.

Stand-ins for cargo and rustc (a small Python script) record what the script asks for and make the files cargo would;
no Rust, MSVC, GPU or game files are needed.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path


BUILD = Path(__file__).resolve().parents[1] / "d3d12" / "scripts" / "build-nvidia.ps1"
POWERSHELL = shutil.which("powershell.exe") or shutil.which("pwsh")
GNU = "x86_64-pc-windows-gnu"
MSVC = "x86_64-pc-windows-msvc"
# What the script has always asked cargo for (-NoDlss).
TODAY = ["build", "--locked", "--profile", "diag", "-p", "leonida", "--features", "diagnostics,mimalloc"]

# rustc -vV: the host line from TEST_RUST_HOST (none when empty), the exit status from TEST_RUSTC_STATUS.
# rustc --print sysroot: TEST_RUST_SYSROOT, or exit status 1 when it is unset.
# cargo: records its arguments and makes leonida.exe and leonida.pdb (TEST_CARGO_MAKES) where cargo puts them,
# target/<triple>/diag with --target and target/diag without, dated TEST_CARGO_MTIME (seconds) when set.
STAND_IN = r'''
import json
import os
import sys
from pathlib import Path

tool, args = sys.argv[1], sys.argv[2:]
log = Path(os.environ["TEST_RUST_LOG"])
if tool == "rustc":
    (log / "rustc-cwd.txt").write_text(os.getcwd(), encoding="utf-8", newline="\n")
    if args == ["--print", "sysroot"]:
        if not os.environ.get("TEST_RUST_SYSROOT"):
            sys.exit(1)
        print(os.environ["TEST_RUST_SYSROOT"])
        sys.exit(0)
    print("rustc 1.98.1 (stand-in)")
    print("binary: rustc")
    if os.environ.get("TEST_RUST_HOST"):
        print("host: " + os.environ["TEST_RUST_HOST"])
    print("release: 1.98.1")
    sys.exit(int(os.environ.get("TEST_RUSTC_STATUS", "0")))
(log / "cargo-args.json").write_text(json.dumps(args), encoding="utf-8", newline="\n")
target = args[args.index("--target") + 1] if "--target" in args else None
out = Path("target", target, "diag") if target else Path("target", "diag")
out.mkdir(parents=True, exist_ok=True)
for kind in os.environ.get("TEST_CARGO_MAKES", "exe,pdb").split(","):
    if kind:
        made = out / ("leonida." + kind)
        made.write_text(target or "host", encoding="utf-8", newline="\n")
        if os.environ.get("TEST_CARGO_MTIME"):
            os.utime(made, (float(os.environ["TEST_CARGO_MTIME"]),) * 2)
'''


@unittest.skipUnless(POWERSHELL, "requires PowerShell")
class MsvcTargetTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="leonida_msvc_target_", ignore_cleanup_errors=True)
        self.addCleanup(temp.cleanup)
        base = Path(temp.name)
        self.root = base / "d3d12"
        self.diag = self.root / "target" / "diag"
        self.script = self.root / "scripts" / BUILD.name
        self.script.parent.mkdir(parents=True)
        shutil.copyfile(BUILD, self.script)
        self.log = base / "log"
        tools = base / "tools"
        for folder in (self.log, tools):
            folder.mkdir()
        stand_in = tools / "stand_in.py"
        stand_in.write_text(STAND_IN, encoding="utf-8", newline="\n")
        for tool in ("cargo", "rustc"):
            if os.name == "nt":
                (tools / f"{tool}.cmd").write_text(
                    f'@"{sys.executable}" -I "{stand_in}" {tool} %*\n@exit /b %errorlevel%\n',
                    encoding="utf-8", newline="\r\n")
            else:
                path = tools / tool
                path.write_text(f'#!/bin/sh\nexec "{sys.executable}" -I "{stand_in}" {tool} "$@"\n',
                                encoding="utf-8", newline="\n")
                path.chmod(0o755)
        # A toolchain with the msvc target's standard library installed beside the GNU host's, as rustup lays it out.
        self.sysroot = base / "toolchain"
        for triple in (GNU, MSVC):
            libs = self.sysroot / "lib" / "rustlib" / triple / "lib"
            libs.mkdir(parents=True)
            (libs / "libcore-0123456789abcdef.rlib").write_bytes(b"")
        # The stand-ins come first on PATH, so this PC's own Rust does not decide.
        self.env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ["PATH"], TEST_RUST_LOG=str(self.log),
                        TEST_RUST_SYSROOT=str(self.sysroot))

    def build(self, **env):
        """Runs the script; returns its exit status, its output and the arguments cargo got (None if not run)."""
        (self.log / "cargo-args.json").unlink(missing_ok=True)
        result = subprocess.run(
            [POWERSHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
             "-File", str(self.script), "-NoDlss"],
            env=dict(self.env, **env), capture_output=True, encoding="utf-8", errors="replace", timeout=60,
        )
        recorded = self.log / "cargo-args.json"
        args = json.loads(recorded.read_text(encoding="utf-8")) if recorded.exists() else None
        return result.returncode, result.stdout + result.stderr, args

    def stale_gnu_build(self):
        """A GNU leonida.exe left in target/diag by an earlier build."""
        self.diag.mkdir(parents=True)
        (self.diag / "leonida.exe").write_text("stale gnu build", encoding="utf-8", newline="\n")

    def test_gnu_host_builds_the_msvc_target_into_target_diag(self):
        self.stale_gnu_build()
        status, output, args = self.build(TEST_RUST_HOST=GNU)
        self.assertIsNotNone(args, output)
        self.assertIn("--target", args, output)
        at = args.index("--target")
        self.assertEqual(args[at + 1], MSVC, output)
        self.assertEqual(args[:at] + args[at + 2:], TODAY, output)
        self.assertEqual(status, 0, output)
        # Where the play scripts and the launcher take it, in place of the stale GNU build.
        self.assertEqual((self.diag / "leonida.exe").read_text(encoding="utf-8"), MSVC)
        self.assertEqual((self.diag / "leonida.pdb").read_text(encoding="utf-8"), MSVC)
        self.assertEqual((self.diag / "built-with.txt").read_text(encoding="ascii").strip(), "diagnostics,mimalloc")
        # rustc was asked from the d3d12 folder, where rust-toolchain.toml picks the toolchain cargo builds with.
        self.assertTrue(Path((self.log / "rustc-cwd.txt").read_text(encoding="utf-8")).samefile(self.root))
        self.assertIn(GNU, output)
        self.assertIn("Built:", output)

    def test_gnu_host_copy_is_newer_than_the_build_it_replaces(self):
        # play-nvidia.ps1 refreshes its leonida_sm.exe copy only from a newer leonida.exe. An msvc build cargo found up
        # to date keeps the date it was made, which can be older than the GNU build (and its leonida_sm.exe) it replaces.
        self.stale_gnu_build()
        smooth_motion_copy = self.diag / "leonida_sm.exe"
        shutil.copyfile(self.diag / "leonida.exe", smooth_motion_copy)
        os.utime(smooth_motion_copy, (time.time() - 60, time.time() - 60))
        status, output, args = self.build(TEST_RUST_HOST=GNU, TEST_CARGO_MTIME=str(time.time() - 3600))
        self.assertEqual(status, 0, output)
        self.assertEqual((self.diag / "leonida.exe").read_text(encoding="utf-8"), MSVC)
        self.assertGreater((self.diag / "leonida.exe").stat().st_mtime, smooth_motion_copy.stat().st_mtime)

    def test_gnu_host_without_a_pdb_still_copies_the_exe(self):
        status, output, args = self.build(TEST_RUST_HOST=GNU, TEST_CARGO_MAKES="exe")
        self.assertIsNotNone(args, output)
        self.assertIn("--target", args, output)
        self.assertEqual(status, 0, output)
        self.assertEqual((self.diag / "leonida.exe").read_text(encoding="utf-8"), MSVC)
        self.assertFalse((self.diag / "leonida.pdb").exists())

    def test_gnu_host_fails_when_the_msvc_exe_is_not_there(self):
        # cargo says it built, but leonida.exe is not where the msvc target puts it (a CARGO_TARGET_DIR elsewhere):
        # the stale build in target/diag must not be announced as built.
        self.stale_gnu_build()
        status, output, args = self.build(TEST_RUST_HOST=GNU, TEST_CARGO_MAKES="")
        self.assertNotEqual(status, 0, output)
        self.assertFalse((self.diag / "built-with.txt").exists(), output)
        self.assertNotIn("Built:", output)

    def test_gnu_host_without_the_msvc_target_says_how_to_add_it(self):
        # Without the target's standard library cargo stops at "can't find crate for `core`"; the launcher shows this
        # script's line as it is, so the line holds the command.
        shutil.rmtree(self.sysroot / "lib" / "rustlib" / MSVC)
        self.stale_gnu_build()
        status, output, args = self.build(TEST_RUST_HOST=GNU)
        self.assertIsNone(args, output)
        self.assertNotEqual(status, 0, output)
        self.assertIn("rustup target add x86_64-pc-windows-msvc", output)
        self.assertFalse((self.diag / "built-with.txt").exists(), output)
        self.assertNotIn("Built:", output)

    def test_gnu_host_with_an_unknown_sysroot_leaves_it_to_cargo(self):
        status, output, args = self.build(TEST_RUST_HOST=GNU, TEST_RUST_SYSROOT="")
        self.assertIsNotNone(args, output)
        self.assertIn("--target", args, output)
        self.assertEqual(status, 0, output)
        self.assertEqual((self.diag / "leonida.exe").read_text(encoding="utf-8"), MSVC)

    def test_msvc_host_keeps_todays_cargo_arguments(self):
        status, output, args = self.build(TEST_RUST_HOST=MSVC)
        self.assertEqual(args, TODAY, output)
        self.assertEqual(status, 0, output)
        self.assertEqual((self.diag / "leonida.exe").read_text(encoding="utf-8"), "host")
        self.assertFalse((self.root / "target" / MSVC).exists())

    def test_rustc_failing_keeps_todays_cargo_arguments(self):
        for name, env in (("exit status 1", {"TEST_RUST_HOST": GNU, "TEST_RUSTC_STATUS": "1"}),
                          ("no host line", {"TEST_RUST_HOST": ""})):
            with self.subTest(name):
                status, output, args = self.build(**env)
                self.assertEqual(args, TODAY, output)
                self.assertEqual(status, 0, output)
                self.assertEqual((self.diag / "leonida.exe").read_text(encoding="utf-8"), "host")


if __name__ == "__main__":
    unittest.main()
