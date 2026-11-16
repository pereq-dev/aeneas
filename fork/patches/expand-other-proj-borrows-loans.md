# expand-other-proj-borrows-loans

## Summary

When expanding a symbolic value, `InterpExpansion` (in
`apply_symbolic_expansion_to_aevalues` and `expand_symbolic_value_shared_borrow`)
asserted that *every* borrow projector of the context (`AProjBorrows` /
`EProjBorrows`) had no given back loans (`loans = []`, "Unreachable"), not only
the projectors over the expanded value. The invariant only makes sense for the
expanded value (a value consumed by region abstractions is inaccessible).

It fails, for instance, with `v.iter().filter(closure).cloned().collect()`
followed by a mutation of `v`: ending the iterator region gives back loans in
the borrow projectors over the `Filter` adapter (consumed by `cloned`) in the
abstractions of the closure regions; the next expansion of any unrelated value
(e.g., the `&[u8]` returned by `Vec::deref`) failed.

The assertion is now restricted to the projectors over the expanded value; the
other projectors are left unchanged (as before, when the assertion held).

## Tests

- `tests/src/expand-other-proj-borrows-loans.rs`.
- openmls: `TreeSyncParentNode::compute_tree_hash` (`treesync_node.rs:168`).

## History

- 2026-11-16: created (openmls full extraction).
