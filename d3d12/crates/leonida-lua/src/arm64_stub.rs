// Stub implementations for ARM64 Windows (Lua modding not supported on ARM64)

pub const API_VERSION: u32 = 0;

pub fn enabled() -> bool {
    false
}

pub fn tick() {}

pub fn start() {}

pub mod api {
    pub const API_VERSION: u32 = 0;
    pub fn stub_fn() {}
}

pub mod input {
    pub fn stub_fn() {}
}

pub mod keys {
    pub fn stub_fn() {}
}

pub mod manifest {
    pub fn stub_fn() {}
    pub fn mods_dir() -> Option<std::path::PathBuf> { None }
}

pub mod memory {
    pub fn stub_fn() {}
    pub struct Host;
    pub fn set_host(_: Host) {}
    pub fn set_image(_: u64) {}
}

pub mod platform {
    pub trait Platform {}
    pub struct Real;
    impl Default for Real {
        fn default() -> Self { Real }
    }
}

pub mod runtime {
    pub struct Runtime;
    impl Runtime {
        pub fn new(_platform: std::rc::Rc<dyn crate::platform::Platform>, _config: Config) -> Self { Runtime }
        pub fn pass(&mut self, _frame: u64, _now: std::time::Instant) {}
        pub fn clear_host(&mut self) {}
        pub fn listens(&self) -> bool { false }
    }
    pub struct Config;
    impl Default for Config {
        fn default() -> Self { Config }
    }
    pub enum Status {
        Running,
        Failed(String),
    }
}

pub mod sandbox {
    pub fn stub_fn() {}
}

pub mod settings {
    pub fn stub_fn() {}
}

pub mod input {
    pub fn stub_fn() {}
}

pub mod keys {
    pub fn stub_fn() {}
}

pub mod manifest {
    pub fn stub_fn() {}
    pub fn mods_dir() -> Option<std::path::PathBuf> { None }
}

pub mod memory {
    pub fn stub_fn() {}
    pub struct Host;
    pub fn set_host(_: Host) {}
    pub fn set_image(_: u64) {}
}

pub mod platform {
    pub trait Platform {}
    pub struct Real;
    impl Default for Real {
        fn default() -> Self { Real }
    }
}

pub mod runtime {
    pub struct Runtime;
    impl Runtime {
        pub fn new(_platform: std::rc::Rc<dyn crate::platform::Platform>, _config: Config) -> Self { Runtime }
        pub fn pass(&mut self, _frame: u64, _now: std::time::Instant) {}
        pub fn clear_host(&mut self) {}
        pub fn listens(&self) -> bool { false }
    }
    pub struct Config;
    impl Default for Config {
        fn default() -> Self { Config }
    }
    pub enum Status {
        Running,
        Failed(String),
    }
}

pub mod sandbox {
    pub fn stub_fn() {}
}

pub mod settings {
    pub fn stub_fn() {}
}
