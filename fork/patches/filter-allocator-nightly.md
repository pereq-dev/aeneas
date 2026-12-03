# filter-allocator-nightly

## Summary

`filter_marker_traits` (`src/PrePasses.ml`) removes every unstable subtrait
of `core::alloc::Allocator` along with `Allocator` itself: `AllocatorNightly`,
`AllocatorClone`, `StaticAllocator` and `GlobalAllocator`. Recent Rust
toolchains (nightly-2026-11-25, used by charon since `6c9d786a`) bound the
allocator parameter of standard library items with them, for instance:

- `AllocatorNightly`: `Vec::drain`, `splice` and `extract_if`, and the
  `From<Vec<T, A>>`/`From<Box<T, A>>` impls of `Rc`, `Arc`, `VecDeque` and
  `BinaryHeap`;
- `AllocatorClone`: the `Clone` impls of `Rc`, `Arc` and their `Weak`s,
  `Rc::make_mut`, and the `Clone` and `Drop` impls of `BTreeMap`;
- `StaticAllocator`: `Box::into_pin` and the `From<Box<T, A>>` impl of
  `Pin<Box<T, A>>`;
- `GlobalAllocator`: the blanket `GlobalAlloc` impl.

Without the filter, the extracted code declares these traits and their
instances for `Global`, and passes the instances to these items; models of the
items (e.g. hax's core models) then fail with unknown instances. Suitable for
upstream.

## Invariants

- No `Allocator` subtrait of `core::alloc`, nor any instance or clause of one,
  survives the prepass.

## Tests

- `tests/src/allocator-subtraits.rs` (`tests/lean/AllocatorSubtraits.lean`):
  method and trait-impl bounds of `AllocatorNightly`, `AllocatorClone` and
  `StaticAllocator`. Without the patch, the output declares these traits and
  passes `Global`'s instances of them (checked on 2026-12-03).

## Rebase notes

- Drop this patch once upstream's `filter_marker_traits` filters these
  traits. When a Rust toolchain bump adds another `Allocator` subtrait to
  `core::alloc`, add it to the list.

## History

- 2026-12-03: added.
