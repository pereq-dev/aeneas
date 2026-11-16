# unsize-boxed-array-borrows

## Summary

`vec![x]` with `x : &T` casts the output of `Box::new([x])` from
`Box<[&T; 1]>` to `Box<[&T]>` (unsized cast). The target type of the cast
comes from the function body and has body regions: the symbolic value
introduced for the output had a type with body regions, which failed later
("ty_regions shouldn't be called on erased or body regions", `TypesUtils`,
reported without source location, e.g. from `bottom_in_value` in
`assign_to_place`).

`InterpExpressions.eval_unary_op_symbolic`: for a cast from a boxed array to
a boxed slice whose target type has body (or erased) regions, we proceed like
for a call to a function of signature `fn<'r>(Box<[&'r T; N]>) -> Box<[&'r T]>`
(similarly to the existing cast to `&dyn Trait`): fresh region `'r`, fresh
symbolic output of type `Box<[T']>` (`T'` = the element type with its regions
replaced by `'r`), and a region abstraction (kind `CopySymbolicValue`, no
computational content) containing the borrows of the input projected on `'r`
and the loans of the output. Ending `'r` (needed before ending any borrow of
the input) invalidates the output. Restricted to element types without
mutable borrows (an error is raised otherwise): the abstraction doesn't give
back anything, so it doesn't change the translation (the cast is still
translated with `Array.to_slice`).

## Tests

- `tests/src/unsize-boxed-array-borrows.rs`.
- openmls: `TreeSyncDiff::encryption_keys`,
  `StagedCommit::credentials_to_verify` and its closure (`call_mut`): the 4
  `ty_regions` errors of run 5 (the 4th, `TreeSyncDiff::resolution`, now fails
  on "unsupported nested borrows", like `filtered_copath_resolutions`).

## History

- 2026-11-16: created (openmls full extraction).
