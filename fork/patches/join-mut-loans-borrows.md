# join-mut-loans-borrows

## Summary

`match_mut_loans` (joins of contexts, in particular at loop exits) introduces an
abstraction with a fresh region for two different mutable loans, but builds its
values with the type of the loaned value, which has erased regions. When this
value contains borrows (e.g. a slice iterator: `for x in s.iter() { if .. { .. }
else { break } }`), the sanity check of `mk_aignored` failed ("Internal error,
please file an issue", `ValuesUtils.ml` line 43). Supporting it requires
introducing regions for the inner borrows; for now we report "Unimplemented:
joining two different mutable loans over a value containing borrows", with
`cassert_recover` (a recoverable join then duplicates the code after the
branching instead of failing).

## Tests

- `tests/src/join-mut-loans-borrows.rs` (known failure).
- openmls `run4.llbc`: the 1 error from `ValuesUtils.ml` line 43
  (`treemath.rs` 438).

## History

- 2026-11-16: created (openmls full extraction), from a reproducer of the
  borrow/loop triage.
