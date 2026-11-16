# erased-sig-regions

## Summary

When it lifts associated types to type parameters, Charon erases the regions of
the (normalized) associated types in signatures:
`fn nodes(&self) -> impl Iterator<Item = &u32> { self.0.iter().flatten() }` has
the signature
`fn nodes<'a>(&'a N) -> Flatten<Iter<'a, Option<u32>>, &'_ Option<u32>, &'_ u32, option::Iter<'_, u32>>`.
The symbolic interpreter failed on the erased regions (`ty_is_rty` sanity check
in `InterpUtils`, `InterpProjectors`).

`PrePasses.fill_erased_sig_regions` replaces the erased regions of the
signatures with a single region parameter by this parameter. Any region in such
a signature is the parameter, `'static` or locally bound, so this is a sound
over-approximation (the values are considered to borrow from the inputs).
Signatures with several region parameters are left unchanged (still failing).

## Tests

- `tests/src/erased-sig-regions.rs`.
- openmls `run4.llbc`: 5 of the 14 errors from `InterpUtils.ml` line 151 and
  the 2 from `InterpProjectors.ml` line 541 (`TreeSync::nodes`,
  `RatchetTreeIn::nodes` and their callers). The remaining cases
  (`AbDiff::parents`/`leaves`/`raw_parents`, several region parameters and
  `Box<dyn Iterator>`; closures returning iterators, `ty_regions` errors) still
  fail.

## History

- 2026-11-16: created (openmls full extraction).
