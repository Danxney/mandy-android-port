// Stub implementations for ARM64 Windows (console instruction emulation not needed on ARM64)
use windows_sys::Win32::System::Diagnostics::Debug::CONTEXT;

pub fn emulate_console_only(_context: &mut CONTEXT) -> i32 {
    -1 // CONTINUE_EXECUTION
}
