# ended-shared-loan-inner-loans

## Summary

When we reborrow a part of a shared value returned by a function call and the
returned reference then dies:

```rust
let Sender::Member(removed) = qp.sender() else { ... };
// `removed = &((*_4) as Member).0`, then `_4` is dead
```

the region abstraction of the call ends up holding an *ended* shared loan
whose shared value contains the (live) inner shared loan of the reborrow:

```
abs@1 { SB@0, @ended_shared_loan(Sender::Member { _0 = SL@3(s@5) }, _) }
```

Most of the operations on abstractions (the computation of the borrow/loan
maps in `InterpMatchCtxs.compute_abs_borrows_loans_maps`, the merges in
`InterpAbs`, ...) don't support ended shared loans containing loans, and the
reduce of the context joined after a branching failed with "Not implemented
yet" (`InterpMatchCtxs.ml` line 202).

`InterpBorrows.eliminate_ended_shared_loans` (called by
`simplify_dummy_values_useless_abs`, the reduce and the collapse) now replaces
such an ended shared loan with its inner shared loans, as top-level
`ASharedLoan (PNone, lid, v, _)` avalues (like `destructure_abs` does with
`~destructure_shared_values:true`). We only do it when the shared value
contains no borrows (neither outside nor inside the inner loans) and no
mutable loans, and when the child avalue is ignored.

Soundness: the outer loan has ended, so the only remaining obligations of the
abstraction regarding this value are the inner loans. Shared loans give nothing
back, so the translation of the abstraction is unchanged. The inner loans get
the marker `PNone`: we only end shared loans which have no markers.

## Tests

- `tests/src/ended-shared-loan-inner-loans.rs`.
- openmls: `PublicGroupDiff::apply_self_remove_proposals`
  (`apply_proposals.rs` 211) now translates.

## History

- 2026-11-16: created (openmls full extraction, triage 3 bucket h).
