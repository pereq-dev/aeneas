# two-phase-outer-shared-loan

## Summary

`self.store.add(self.context().epoch(), r.clone())` where `r` was obtained
from `self.epoch_secrets().resumption_psk()` (a value borrowed from the whole
`*self` through function calls) failed with "Can not apply a projection to the
⊥ value" (`InterpPaths.ml` line 253) when evaluating `r.clone()`
(`MlsGroup::merge_staged_commit`, `processing.rs:601`).

The reservation `&two-phase-mut (*self).store` was evaluated with a *write*
access, which ends the shared loans of the enclosing values: the shared loan
over `*self` held by the abstraction of `epoch_secrets(&*self)` was ended, and
`r` became ⊥ although it is used before the activation of the two-phase
borrow.

`InterpExpressions.eval_rvalue_ref`: a two-phase borrow now uses a *read*
access, like a shared borrow (Rust's semantics of reservations). The conflicting
loans are ended at the activation: `promote_reserved_mut_borrow` already ends
the outer shared loans containing the reserved loan (`#907`), the loans inside
the value, and the other shared borrows of the loan.

## Tests

- `tests/src/two-phase-outer-shared-loan.rs` (failed before).
- All the existing tests (`two-phase-shared-borrow.rs`, etc.): output
  unchanged.
- openmls (`openmls::group::mls_group::processing` slice):
  `merge_staged_commit` is translated (no other change).

## History

- 2026-11-16: created (openmls full extraction, triage 2).
