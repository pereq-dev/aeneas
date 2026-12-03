//@ [!lean] skip
//! The allocator parameter of some standard library items is bounded by
//! unstable subtraits of `core::alloc::Allocator`: `AllocatorNightly`,
//! `AllocatorClone` and `StaticAllocator`. Like `Allocator`, they must be
//! filtered out: the extracted code must not refer to these traits or to their
//! instances for `Global`.
use std::collections::BTreeMap;
use std::pin::Pin;
use std::rc::Rc;

/// `AllocatorNightly` bound on a method.
pub fn drain_first(v: &mut Vec<u32>) -> Option<u32> {
    v.drain(..).next()
}

/// `AllocatorNightly` bound on a trait impl.
pub fn rc_from_vec(v: Vec<u32>) -> Rc<[u32]> {
    Rc::from(v)
}

/// `AllocatorClone` bound on a trait impl.
pub fn rc_clone(r: &Rc<u32>) -> Rc<u32> {
    r.clone()
}

/// `AllocatorClone` bound on a method.
pub fn rc_make_mut(r: &mut Rc<u32>) {
    *Rc::make_mut(r) = 0;
}

/// `AllocatorClone` bound on a trait impl, on a different type.
pub fn btree_clone(m: &BTreeMap<u32, u32>) -> BTreeMap<u32, u32> {
    m.clone()
}

/// `StaticAllocator` bound on a method.
pub fn box_into_pin(b: Box<u32>) -> Pin<Box<u32>> {
    Box::into_pin(b)
}

/// `StaticAllocator` bound on a trait impl.
pub fn box_pin_from(b: Box<u32>) -> Pin<Box<u32>> {
    Pin::from(b)
}
