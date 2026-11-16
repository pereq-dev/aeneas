# array-borrows-abs-cont

## Summary

`Box::new([x])` where `x` is a shared borrow puts an array of borrows
(`@Array[SB]`) in the region abstraction of the call. Two pre-existing
problems appeared once this abstraction is merged by a join (e.g.
`if let Some(c) = .. { Box::new([c]) } else { Box::new([d]) }`):

- the translation of the continuation of the abstraction translated the array
  pattern/expression like an ADT and crashed with an uncaught
  `Failure "Unreachable"` (`ty_as_adt` in `gtranslate_adt_fields`), which
  aborted the *whole* translation;
- with `-checks`, the type checking of avalues (`Invariants`) rejected `AAdt`
  values of array type.

`SymbolicToPureAbs`: the array and slice patterns/expressions in the
continuations (`eoutput_to_pat`, `tepat_to_tpat`, `einput_to_texpr`) are
ignored when they don't contain mutable borrows for the regions of the
abstraction (they don't give back anything; pure arrays can't be destructured
anyway); otherwise we raise a (recoverable) error. `Invariants`: type check
`AAdt` avalues of array type like the concrete array values.

## Tests

- `tests/src/array-borrows-abs-cont.rs`.
- openmls: needed by `unsize-boxed-array-borrows` (`vec![x]` in a branch:
  `StagedCommit::credentials_to_verify`).

## History

- 2026-11-16: created (openmls full extraction).
