# nonfatal-missing-decls

## Summary

Turns several crashes of the whole run into per-item errors, so that one
untranslatable item does not abort the extraction of a large crate (openmls).
Each was reached on openmls once `funs-analysis-mixed-groups` let the
translation go further:

- `Translate.translate_crate_to_pure`: a failure in the translation of a
  trait *method* signature is reported as a warning and the method is skipped,
  as for function signatures. It aborted on the methods of
  `core::iter::Iterator` whose signatures carry equality constraints on
  associated types that Charon does not lift (`try_for_each`: `R: Try<Output = ()>`;
  `unzip`: `Self: Iterator<Item = (A, B)>`; `copied`/`cloned`:
  `Self: Iterator<Item = &T>`), via the `trait_type_constraints = []` sanity
  check of `SymbolicToPureTypes.translate_fun_sigs`.
- `TypesUtils.ty_regions`: raises a `CFailure` instead of an OCaml `Failure`
  on erased/body/bound regions. Reached by a function returning a closure type
  with erased regions
  (`openmls::treesync::diff::TreeSyncDiff::encryption_keys`).
- `PureMicroPassesGeneral.simplify_trait_calls`: when the impl, the impl method
  or its translated declaration is missing (previous error), the call is left
  unchanged instead of raising.
- `Translate.trait_impl_is_external` and `Extract` (trait method calls, trait
  impl extraction): missing trait declarations raise a `CFailure` instead of
  `Not_found`.

## Invariants

- Translation and extraction errors raise `CFailure`; the per-item handlers of
  `Translate` catch them.

## Tests

- No standalone test: the test runner passes `-abort-on-error`. Checked on
  openmls `run2.llbc` (2026-11-16): the run used to abort on the first of these
  crashes, it now completes.

## History

- 2026-11-16: created (openmls full extraction).
