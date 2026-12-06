// Stub implementations for ARM64 Windows (crash handling not yet ported)

pub fn save_on_crash(_ranges: Vec<(usize, usize, std::path::PathBuf)>) {}

pub fn log_crashes_to(_file: std::path::PathBuf) {}

pub fn log_crash(_text: &str) {}

pub fn note_title_output(_line: &str) {}

pub fn report_crashes() {}

pub unsafe fn report_unhandled(_info: *const std::ffi::c_void) {}

pub fn locate(address: usize) -> String {
    format!("0x{:x}", address)
}
