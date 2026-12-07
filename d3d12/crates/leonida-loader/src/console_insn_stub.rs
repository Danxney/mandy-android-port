// Stub implementations for ARM64 Windows (console instruction emulation not needed on ARM64)
use windows_sys::Win32::System::Diagnostics::Debug::CONTEXT;

pub fn emulate_console_only(_context: &mut CONTEXT) -> i32 {
    -1 // CONTINUE_EXECUTION
}

pub const STUBS_LEN: usize = 0;

pub fn jump(_at: usize, _to: usize) -> Result<Vec<u8>, &'static str> {
    Err("ARM64 stub: jump not implemented")
}

pub fn near(_at: usize) -> Option<usize> {
    None
}
