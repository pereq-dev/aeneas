# missing-items

## Summary

Charon registers (and names, in `item_names`) the items it excludes
(`--exclude`) or fails to translate, but doesn't put their declarations in the
crate. References to them used to crash at the first lookup: internal errors in
`PrePasses.remove_unreachable` ("Internal error: please file an issue") and
in `get_fun_effect_info`, or "Could not find: trait_impl_id: N" during the
extraction.

- `PrePasses.check_missing_items` (first function pre-pass): a body referring to
  a function or trait implementation absent from the crate is ignored, with an
  error naming the missing items. Globals are not checked (the vtables of the
  marker traits are legitimately missing until `remove_vtables`).
- `ExtractBase.ctx_get_raw`: a reference to a missing trait implementation
  outside of a body (e.g. a parent clause of a trait impl) gets an error naming
  it, instead of "Could not find: trait_impl_id: N".
- The lookups of function signatures which fail because of a previous error
  (`get_fun_effect_info`, `translate_fun_decl`) say so instead of "Internal
  error: please file an issue".

## Invariants

- After the pre-passes, the bodies only call functions and use trait
  implementations which are in the crate.

## Tests

- `tests/src/missing-items.rs` (known failure, `--exclude` of the callee).
- openmls (`run4.llbc`): the 104 "Could not find: trait_impl_id" and 21
  "Internal error: please file an issue" become 37 "The trait implementation
  '...' is missing from the crate" (the `Entity` / `Key` impls of `storage.rs`,
  whose parent clauses are the excluded serde impls), 15 "The body refers to
  items which are missing from the crate" (serde visitors and helpers calling
  the excluded `Deserialize` impls, callers of the excluded
  `Iterator::try_for_each`) and 5 "The signature of the function called here
  could not be translated" (callers of `<slice::Iter as Iterator>::find`, whose
  signature is rejected by the higher-ranked implied bounds check).

## History

- 2026-11-16: created (openmls full extraction).
