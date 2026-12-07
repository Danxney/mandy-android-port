// Stub implementations for ARM64 Windows (Lua modding not supported on ARM64)

pub const API_VERSION: u32 = 0;

pub fn enabled() -> bool {
    false
}

pub fn tick() {}

pub fn start() {}

pub mod input {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod keys {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod manifest {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod memory {
    pub use super::stub_fn;
    pub fn stub_fn() {}
    pub struct Host;
    pub fn set_host(_: Host) {}
    pub fn set_image(_: u64) {}
}

pub mod platform {
    pub use super::stub_fn;
    pub trait Platform {}
    pub struct Real;
    impl Default for Real {
        fn default() -> Self { Real }
    }
    pub fn stub_fn() {}
}

pub mod runtime {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod sandbox {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod settings {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod api {
    pub use super::stub_fn;
    pub const API_VERSION: u32 = 0;
    pub fn stub_fn() {}
}

pub mod input {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod keys {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod manifest {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod memory {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod platform {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod runtime {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod sandbox {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

pub mod settings {
    pub use super::stub_fn;
    pub fn stub_fn() {}
}

fn stub_fn() {}
