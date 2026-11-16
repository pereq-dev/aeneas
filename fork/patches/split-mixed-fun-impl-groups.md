# split-mixed-fun-impl-groups

## Summary

Charon reports a *mixed* declaration group when trait impls are mutually
recursive with functions. This happens with recursive types implementing a
trait whose method calls a generic function with the impl itself as argument:
derived `Clone`/`PartialEq`, and the `tls_codec` derives
(`TlsSize`/`TlsSerialize`/`TlsDeserialize`) over `Extension`/`Extensions`,
`LeafNode`, `RatchetTree`, `KeyPackage` in openmls (10 groups). Aeneas
rejected those groups: their functions were not translated, and neither were
the ~300 functions calling into them ("The function called here is missing from
the crate", then signature failures).

The new pre-pass `PrePasses.split_mixed_fun_impl_groups` handles the mixed
groups made only of functions and trait impls. It makes some methods of the
group's trait impls opaque, with a warning per method. The trait impl then only
depends on the signatures of these methods, so the cycles are broken. It then
replaces the group with the strongly connected components of what remains, in
dependency order: the opaque methods, the trait impls, then the other functions
(with bodies, extracted as usual, `partial_fixpoint` when recursive).

The methods are chosen greedily, one at a time: in a mixed component, pick the
in-group method of an in-group impl whose removal leaves the fewest
declarations in mixed components (the first in declaration order on ties), and
repeat until no component is mixed. Dependencies are recomputed from the bodies
after the other pre-passes (`simplify_trait_calls` included), so groups whose
cycle disappears once builtin calls are simplified (e.g. `Box::clone` in a
derived `Clone`) are split without making anything opaque.

Why not keep all the bodies: a trait impl is a record, so it can't go in a
`mutual` block of `def`s. Inlining the record at its uses doesn't help either:
the recursive functions are then passed to higher-order functions (in openmls,
opaque `tls_codec` functions such as the `Vec<T: Size>` impls), and Lean's
`partial_fixpoint` can't prove the monotonicity of a call to an axiom taking
the recursive function as argument.

With `-split-files`, the opaque methods go to `FunsExternal_Template.lean`
like any other opaque local function. Their definitions have to be provided in
`FunsExternal.lean`.

Mixed groups with types, globals or trait declarations are left unchanged and
still reported as errors.

## Invariants

- After the pass, a mixed group contains a type, a global or a trait
  declaration, or its splitting failed (which should not happen: a mixed
  component always has an impl method in it).
- Every function made opaque by the pass gets a warning naming it.

## Tests

- `tests/src/mixed-fun-impl-rec.rs`: `impl Size for &Tree` forwarding to
  `<Tree as Size>::size`, which calls the generic `size_of` on `&Tree`. The
  forwarding method `<&Tree as Size>::size` becomes an `axiom`, the bigger
  `<Tree as Size>::size` keeps its body and comes after the impl. Also a
  derived `Clone` on a recursive `List` (split without opaque method). The test
  runner passes `-abort-on-error`: the warning doesn't abort. The Lean output
  was not compiled (no Lean toolchain in the environment on 2026-11-16).
- openmls (2026-11-16, `-backend lean -core-models-lib -split-files -specs hax`):
  the mixed groups are all split, 11 methods become opaque on `run2.llbc` (15
  warnings on `full.llbc`), e.g. `Extension::tls_serialized_len` while the
  `Extensions<T>`, `RatchetTreeIn`, `LeafNodePayload`, `LeafNodeIn` methods of
  the same group keep their bodies.

  | | run2 before | run2 after | full before | full after |
  |---|---|---|---|---|
  | signature failures | 318 | 7 | 376 | 9 |
  | "missing from the crate" | 263 | 0 | 281 | 0 |
  | "Mixed-recursive declaration groups" | 60 | 0 | 90 | 0 |
  | errors (total) | 1880 | 449 | 3076 | 1467 |

## History

- 2026-11-16: created (openmls full extraction).
