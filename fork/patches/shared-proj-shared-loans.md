# shared-proj-shared-loans

## Summary

`apply_proj_borrows_on_shared_borrow` failed ("Unreachable") on loans inside a
shared value. A shared value can contain shared loans: with a two-phase borrow,
`self.diff.compute(*self.ctx())` reserves `(*self).diff` (shared loan) then
borrows `*self`. The projector now dives into the shared loans (mutable loans
are still unexpected).

## Tests

- `tests/src/two-phase-shared-borrow.rs`.
- openmls `run4.llbc`: the 17 "Unreachable" from `InterpProjectors.ml` line 84
  (`PublicGroupDiff::group_context()` called in the arguments of a method on
  `self.diff`, `TlsSerialize` derives over structs with references, ...) are
  gone.

## History

- 2026-11-16: created (openmls full extraction).
