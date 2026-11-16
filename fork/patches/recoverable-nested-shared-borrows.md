# recoverable-nested-shared-borrows

## Summary

Joining the contexts after a `match` on a shared value which contains borrows
(`&NodeType<'a>`, `&(TreeNodeIndex, NodeReference<'a>)`) requires
destructuring, in the region abstractions, shared loans whose shared value
contains (shared) borrows. `InterpBorrows.destructure_abs` doesn't support it
("Nested borrows are not supported yet: borrow inside a shared value in a
region abstraction", see `reborrow-shared-nested-symbolic`).

`destructure_abs` now takes an optional `?recoverable` (default `false`), and
the failure is a `craise_recover`. `InterpJoin.join_ctxs` passes its
`recoverable`, so for the joins after a branching (not the loops) we don't join
and duplicate the code after the branching instead (see
`recoverable-join-failures`; the number of recoveries per function is bounded).

Supporting the join itself would require joining shared values containing
borrows into symbolic values with borrow projectors (real nested borrows
support), which we don't do.

Soundness: recovering only duplicates the code after the branching.

## Tests

- `tests/src/join-nested-shared-borrows.rs` (2 functions; both failed before).
- openmls: `hashes.rs` 71 (`NodeType::tls_serialized_len`, derived
  `tls_codec::Size`) is translated. The recursive versions of the
  `treesync::diff` helpers (openmls patches proposed in triage 3) rely on it.

Not fixed: the same failure in loops (fixed points, not recoverable), e.g.
`for (_, node) in resolution.iter() { match node { .. } .. }` over a
`&[(_, NodeReference<'a>)]`; loops over slices whose elements contain borrows
fail anyway (other nested borrows errors in `destructure_abs`, markers left by
the collapse).

## History

- 2026-11-16: created (openmls full extraction, triage 3).
