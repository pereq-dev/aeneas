# fn-item-regions

## Summary

Function items used as closures (`v.iter().map(E::ty)`,
`x.unwrap_or_else(U::default)`, `x.map(W::from)`): Charon generates
`FnOnce`/`FnMut` implementations whose `self` type is the function item type
`TFnDef`, which binds the late-bound regions of the function
(`for<'a> E::ty<'a>`). The types analysis, the regions hierarchies, the
symbolic interpreter and the pure translation rejected these types ("Unimplemented",
"Unimplemented: found an occurrence of a lifetime constraint relating a
higher-ranked lifetime to a free lifetime", `ty_is_rty` sanity checks, "Arrow
types are not supported yet").

- `PrePasses.erase_fn_def_regions` (first crate pre-pass): removes the regions of
  the function item types (bound regions and region arguments). A function item
  is a zero-sized value without borrows: its regions are irrelevant.
- `SymbolicToPureTypes`: a function item type contains no borrows in the
  computation of the backward types; `translate_fn_def_ty` translates the type
  of a function item, now also for trait methods (`TraitMethod`, e.g.
  `U::default`), as the forward function type instantiated with the arguments
  (trait arguments followed by the method arguments). Same for the values
  (`VaFnDef`).

## Invariants

- After the pre-passes, `TFnDef` types have no regions.

## Tests

- `tests/src/fn-item-closures.rs` (the Lean output was not compiled: no Lean
  toolchain in the environment).
- openmls `run4.llbc`: the 14 "Unimplemented" errors, 2 of the 6 "lifetime
  constraint relating a higher-ranked lifetime to a free lifetime" and the 2
  cascading "Internal error: please file an issue" in `Translate.ml` are gone.

## History

- 2026-11-16: created (openmls full extraction).
