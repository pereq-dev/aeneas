# filter-constrained-trait-methods

## Summary

Some trait methods are only callable when the trait's own associated type has a
given shape, e.g. the methods of `core::iter::traits::iterator::Iterator`:

- `cloned` / `copied`: `Self: Iterator<Item = &'a T>`;
- `unzip`: `Self: Iterator<Item = (A, B)>`.

Charon lifts `Item` to a type parameter `Self_Item` of the trait, but it can not
substitute the constraint `Self_Item = &'a T` away in the binder of the method
(`Self_Item` is bound by the trait, `T` by the method), so the method binder
keeps a `trait_type_constraints` entry. The translation of the method signature
then hits the `trait_type_constraints = []` sanity check of
`SymbolicToPureTypes.translate_fun_sigs`, which made the translation of the
**whole** trait declaration fail (`SymbolicToPure.translate_trait_decl`
translates the signature of every method; `nonfatal-missing-decls` only made
the earlier, separate method-signature pass skip the method). On openmls, every
use of `Iterator` then failed with "Could not find: trait_decl_id: N".

The new pre-pass `PrePasses.filter_constrained_trait_methods` removes such
methods from the trait declarations and from the method maps of their
implementations, with a warning naming the method and the constraint. The
functions implementing the methods are kept: Charon calls the default method
(e.g. `core::iter::traits::iterator::Iterator::cloned`) directly whenever the
implementation is known, which is the case for every call in openmls. A call
through the trait (`I::cloned` with `I` a generic parameter) fails for the
calling function only, with an explicit message
(`InterpStatements`, lookup of the trait method).

Supporting the constraints instead would require an equality hypothesis in the
method field of the trait structure (`Self_Item = T`), and a matching proof at
every implementation and call; `unzip` (`Self_Item = (A, B)`) can not be
handled by substitution at all.

Not addressed: trait *declarations* whose own generics carry constraints
(e.g. `core::ops::try_trait::Residual`).

## Invariants

- No method binder of a trait declaration has `trait_type_constraints` after
  the pre-passes; the methods of a trait impl are a subset of the methods of
  its trait declaration.

## Tests

- `tests/src/iterator-assoc-constraints.rs` (`.cloned()`, `.copied()`,
  `.unzip()` and a generic `Iterator` bound, with `-core-models-lib`): used to
  abort on the sanity check, now extracts.

## History

- 2026-11-16: created (openmls full extraction).
