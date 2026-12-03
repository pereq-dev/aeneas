//@ [!lean] skip
//! `Vec::drain` bounds its allocator parameter with the unstable
//! `core::alloc::AllocatorNightly` trait (a subtrait of `Allocator`). Like
//! `Allocator`, it must be filtered out: the extracted code must not refer to
//! an instance of it.

pub fn drain_first(v: &mut Vec<u32>) -> Option<u32> {
    v.drain(..).next()
}
