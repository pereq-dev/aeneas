# filter-allocator-nightly

## Summary

`filter_marker_traits` (`src/PrePasses.ml`) removes `core::alloc::AllocatorNightly`
along with `core::alloc::Allocator`. Recent Rust toolchains (nightly-2026-11-25,
used by charon since `c15e066e`) bound the allocator parameter of some
`Vec` methods (`drain`, `splice`, `extract_if`) with this unstable subtrait of
`Allocator`. Without the filter, the extracted code declares the trait, an
instance for `Global`, and passes that instance to these methods; models of the
methods (e.g. hax's core models) then fail with an unknown instance. Suitable
for upstream.

## Invariants

- No `Allocator` or `AllocatorNightly` trait, instance or clause survives the
  prepass.

## Tests

- `tests/src/vec-drain.rs` (`tests/lean/VecDrain.lean`): without the patch,
  the output contains `core.alloc.AllocatorNightly` and passes
  `alloc.alloc.Global.Insts.CoreAllocAllocatorNightly` to `Vec.drain`
  (checked on 2026-12-03).

## Rebase notes

- Drop this patch once upstream's `filter_marker_traits` filters
  `AllocatorNightly`.

## History

- 2026-12-03: added.
