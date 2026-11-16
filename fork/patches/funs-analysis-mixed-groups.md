# funs-analysis-mixed-groups

## Summary

`FunsAnalysis.analyze_module` stopped at the first mixed declaration group
(e.g. a trait impl mutually recursive with functions): the error was reported,
but none of the groups after it in the declaration order were analyzed. Every
function declared after such a group then had no analysis result, and the
translation of its signature failed in `compute_raw_fun_effect_info` with a
bare "Internal error: please file an issue" (`[%silent_unwrap_opt_span]`).

On openmls (`run2.llbc`, 10 mixed groups coming from the `tls_codec` derives
over the recursive `Extension`/`LeafNode`/`RatchetTree` types), this made
4,334 of the ~7k signatures fail. The analysis now reports the mixed group
and moves on to the next group. The functions *of* the mixed group are still
not analyzed (mixed groups are unsupported), so their callers still fail, with
"The function called here is missing from the crate". Suitable for upstream.

## Invariants

- Every function of a non-mixed function group has an analysis result unless
  its own analysis failed.

## Tests

- No standalone test: the test runner passes `-abort-on-error`, which stops at
  the mixed group error. Manual repro (checked on 2026-11-16): a crate with
  `trait Size { fn size(&self) -> usize; }`, `enum Tree { Leaf, Node(Box<Tree>) }`,
  `fn size_of<T: Size>(x: T) -> usize { x.size() }`,
  `impl Size for &Tree { fn size(&self) -> usize { Tree::size(*self) } }`,
  `impl Size for Tree` calling `size_of(&**b)` in the `Node` case, and a later
  `pub fn after(x: u32) -> u32 { x }`. Without the fix, the signature of
  `after` fails; with it, `after` is extracted.

## History

- 2026-11-16: created (openmls full extraction).
- 2026-11-16: the mixed groups of functions and trait impls are now split by
  `split-mixed-fun-impl-groups`; this patch still matters for the other mixed
  groups (with types, globals or trait declarations).
