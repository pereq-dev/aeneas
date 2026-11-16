//@ [!lean] skip
//! Static shared borrows nested inside shared borrows, in functions with loops.
//!
//! This mimics the expansion of the `log` macros (`log::debug!(..)`), which
//! call `log::__private_api::log(.., &(target, module_path!(), loc()), ..)`
//! where `loc()` returns a `&'static Location<'static>`. The region
//! abstractions owning the static region (which can't be ended) used to keep
//! the ended shared loan of the `Location<'static>` and the projections of the
//! nested static borrows, making the joins of the loops fail with "Nested
//! borrows are not supported yet". As static shared borrows are never given
//! back, we now forget them.

#[track_caller]
#[inline(never)]
pub fn loc() -> &'static core::panic::Location<'static> {
    core::panic::Location::caller()
}

#[inline(never)]
pub fn log(_target: &(&str, &'static str, &'static core::panic::Location<'static>), x: u32) -> u32 {
    x
}

pub fn debug(x: u32) -> u32 {
    log(&("target", "module", loc()), x)
}

pub fn log_in_loop(v: &[u32]) -> u32 {
    let mut s = 0;
    let mut i = 0;
    while i < v.len() {
        log(&("target", "module", loc()), v[i]);
        s = v[i];
        i += 1;
    }
    s
}

pub fn log_before_loop(v: &[u32]) -> u32 {
    log(&("target", "module", loc()), 0);
    let mut s = 0;
    let mut i = 0;
    while i < v.len() {
        s = v[i];
        i += 1;
    }
    s
}

pub fn location_in_loop(n: u32) -> u32 {
    let mut i = 0;
    while i < n {
        let _ = loc();
        i += 1;
    }
    i
}
