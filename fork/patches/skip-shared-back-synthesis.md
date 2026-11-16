# skip-shared-back-synthesis

## Summary

The symbolic interpreter synthesizes one backward function per region group of
the signature, even for the groups which only appear in shared borrows. The
backward functions of those groups have no inputs and no outputs: they are
filtered by the translation to pure (`compute_back_tys`) and never emitted.
Synthesizing them is only a (redundant) borrow-check of the outlives relations
between the signature regions, and it can fail.

It fails on the `call`/`call_mut`/`call_once` methods of closures returning
shared borrows derived from their *arguments*, e.g. `.map(|node|
node.credential())`. Charon gives distinct regions to the argument and the
output of the generated method and drops the outlives constraint between them:

    fn call_once<'_0, '_1>(_1: {closure}<'_0, '_1>, tupled_args: (&'_0 Leaf,)) -> &'_1 u32

Ending the region group of `'_1` then requires ending the input abstraction of
`'_0`, which is not an ancestor: "Can't end abstraction N as it is set as
non-endable". (The ad-hoc pre-pass `fix_closure_lifetimes` only repairs the
case where the output borrows from the *captured state*.)

`Interp.evaluate_function_symbolic` now skips the synthesis of the backward
functions of the region groups which don't appear in any mutable borrow of the
inputs or the output (`region_group_has_mut_borrows`), and uses a trivial
`Return` instead. Shared borrows were already checked by rustc. The region
groups with mutable borrows are still synthesized (and still borrow-checked:
the negative tests `borrow-check-negative`/`loops-borrow-check-negative` still
report the same errors).

openmls: removes all but one of the 56 "Can't end abstraction N as it is set as
non-endable" errors (the remaining one, `SecretTree::ratchet_mut`, returns a
mutable borrow).

Regression test: `tests/src/closure-return-arg-ref.rs`.
