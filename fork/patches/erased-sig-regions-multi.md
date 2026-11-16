# erased-sig-regions-multi

## Summary

Extends `erased-sig-regions` to signatures with several region parameters
(`impl Iterator` returned by methods of types with lifetime parameters, e.g.
`AbDiff<'a, L, P>::leaves(&self)`, whose signature is
`fn leaves<'_0, '_1>(&'_1 AbDiff<'_0>) -> SortedIter<..., (LeafNodeIndex, &'_ L)>`).
The symbolic interpreter failed on the erased regions (`ty_is_rty` sanity check
in `InterpUtils` line 151: "Internal error, please file an issue").

`PrePasses.fill_erased_sig_regions`: when there are several region parameters,
the erased regions are replaced by the *shortest* region parameter appearing
in the inputs, i.e. the one outlived by all the other region parameters
appearing in the inputs, according to the (reflexive-transitive closure of
the) outlives predicates of the signature (Charon includes the implied bounds,
e.g. `'_0: '_1` for `&'_1 AbDiff<'_0>`). The output can only borrow from the
inputs (or be `'static`), so its regions outlive that region: tying the output
to that region is an over-approximation (the interpreter is more restrictive
in the caller, never less). If no such region exists, the signature is left
unchanged (still failing as before).

Restriction (review by agent d): with several region parameters, the
signature is only filled when it contains no mutable borrows (no `&mut`, no
ADT whose region parameters may be used in a mutable borrow according to
Charon's `mutability` analysis; for `LtUnknown` parameters, e.g. closures, we
look at the fields; opaque types with unknown mutability, trait objects and
function pointers count as mutable). The values then only contain shared
borrows, which are never given back: attaching them to a shorter region only
makes the interpreter end them earlier (more restrictive), and cannot make a
backward function miss an update. With mutable borrows, an output borrow
attached to the wrong region could have its given-back value routed to the
wrong backward function, so we leave those signatures unchanged.

## Tests

- `tests/src/erased-sig-regions-multi.rs` (method of `D<'a>` returning an
  iterator; associated function whose impl region does not appear in the
  inputs; callers).
- openmls (`openmls::binary_tree::array_representation::diff` LLBC): all 8
  `InterpUtils.ml` line 151 errors of `diff.rs` 200/226/252/262
  (`AbDiff::raw_leaves`, `raw_parents`, `leaves`, `parents` and the
  `StagedAbDiff` wrappers) are gone; the output types are as expected.

## History

- 2026-11-16: created (openmls full extraction, triage 2).
