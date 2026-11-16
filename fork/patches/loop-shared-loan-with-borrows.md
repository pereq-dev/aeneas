# loop-shared-loan-with-borrows

## Summary

In a loop whose body uses `&self` where `self : &Foo<'a>` and `Foo` contains a
reference (e.g. `TreeSyncDiff<'a>` in `TreeSyncDiff::encrypt_group_secrets`),
the loop fixed point contains a region abstraction (without markers) holding a
shared loan whose shared value contains a shared borrow. Two checks rejected
it:

- `collapse_ctx` failed with the (recoverable) "Joining region abstractions
  containing shared loans whose shared value contains borrows is not supported
  yet" as soon as a *non-frozen* abstraction contained such a loan. But the
  collapse never explores nor modifies the abstractions without markers: the
  check (`ctx_has_borrows_in_shared_loans_of_marked_abs`) now ignores them, and
  `collapse_ctx_collapse` no longer explores them (it explored them, but never
  merged them since it only merges marked elements).
- The fixed-point match (`MakeMatcher.match_tavalues`, shared loans) required
  the shared value to have no borrows ("Could not match the contexts"); the
  shared borrows inside it are matched like the other shared borrows. We now
  only reject mutable borrows.

As a side effect, a few joins which previously failed (recoverable error, the
code after the branching was duplicated) now succeed: `tests/lean/JoinDuplicate.lean`
loses its duplicated branches.

## Tests

- `tests/src/loop-shared-loan-with-borrows.rs`.
- openmls `run5.llbc`: `treekem.rs:228` (`encrypt_group_secrets`).

## History

- 2026-11-16: created (openmls full extraction, triage2 bucket a).
