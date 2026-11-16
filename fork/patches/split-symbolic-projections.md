# split-symbolic-projections

## Summary

The reduce and collapse operations (joins, loop fixed points) look for the dual
of an element (the loan projector of a borrow projector, or the same projector
with the complementary marker) by using normalized projection types as keys.
This fails when a symbolic value is projected over all its regions by one
region abstraction, and by several region abstractions (each owning a subset of
its regions) on the other side. This happens with:

- iterators returned as `impl Iterator` whose hidden type contains a closure
  with several region parameters (`FilterMap<Iter<'a, T>, {closure}<'a, 'a>>`):
  `Iterator::next` instantiates the region parameters with different regions,
  hence one function call region abstraction per region (the
  `ProposalQueue::*_proposals()` iterators of openmls);
- values with several regions returned from inside a loop
  (`return Some((&t.s, &t.leaves))`).

The markers could then not be eliminated ("Internal error", `InterpReduceCollapse`
line 1151), and merging two abstractions with intersecting projections of the
same symbolic value failed on a sanity check (`InterpAbs` line 985).

Fix:

- `InterpReduceCollapse.merge_split_symbolic_projections` (called at the start
  of `reduce_ctx_with_markers`, hence for reduce and collapse): if a projection
  `p` of a symbolic value has a dual which intersects it but is not equal to it,
  and another (non-fixed) abstraction contains a projection with the same kind
  and marker which is disjoint from `p` but intersects the dual, merge the two
  abstractions. The merges are recorded in the merge sequence.
- `InterpAbs.merge_abstractions`: after a merge, two projections of the same
  symbolic value over the same (normalized) type are deduplicated (unmarked
  projections absorb marked ones), with markers (`merge_abstractions_merge_markers`)
  or without (`merge_abstractions_dedup_projs`, used when replaying merge
  sequences).
- `InterpAbs.convert_value_to_output_avalues` gave the shared borrows it puts
  in an abstraction a fresh region not owned by the abstraction (caught by the
  `-checks` typing invariant once those abstractions got merged): they now use
  the projection type.
- Merging abstraction continuations which take as input different projections
  of the same symbolic value (mutable case) now fails with an explicit
  "Unimplemented" instead of a sanity check.

Soundness: merging region abstractions only adds constraints (the merged
abstraction ends all its regions at once); the deduplicated projections are
identical once relative to the owned regions of the merged abstraction.

## Tests

- `tests/src/split-symbolic-projections.rs` (3 functions failed before).
- openmls `run5.llbc`: see the commit message.

## History

- 2026-11-16: created (openmls full extraction, triage2 bucket a).
