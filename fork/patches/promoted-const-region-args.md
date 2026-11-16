# promoted-const-region-args

## Summary

Charon gives the promoted constants of closures the generics of the closure,
including its region parameters (and the regions of the constant's type), but
references them with fewer region arguments, often none
(`_8 = copy f::{closure}::{promoted_const}` for
`const f::{closure}::{promoted_const}<'_0>`). The instantiation of the
initializer's signature failed ("Internal error, please file an issue",
`InterpUtils.instantiate_fun_sig`).

`PrePasses.fix_global_region_args` (crate-level, before `anon_consts_to_calls`
turns the global accesses into calls) gives the references to globals as many
erased region arguments as the global has region parameters, when the numbers
differ (and the numbers of type arguments match). Regions are erased in bodies
anyway.

## Tests

- `tests/src/closure-promoted-const.rs` (`v.iter().any(|e| e.ty() == T::B)`).
- openmls `run4.llbc`: the 15 errors from `InterpUtils.ml` line 1022 (closures
  of `find`/`any` comparing with an enum constant, serde visitors) are gone.

## History

- 2026-11-16: created (openmls full extraction).
