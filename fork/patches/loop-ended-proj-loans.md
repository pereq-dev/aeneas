# loop-ended-proj-loans

## Summary

A call to `next` on a temporary iterator before a loop:

```rust
let first = q.iter().next().copied();
for x in q.iter() { ... }
```

leaves the region abstraction of the `next` call in the context, with an
ended ignored mutable borrow whose given back value is an ended loan
projector:

```
abs@4 { @ended_ignored_mut_borrow((s@4 <: Iter<'3, u32>), ended_aproj_loans (_)),
        ⌊s@5 <: Option<&'3 u32>⌋ }
```

When matching the loop fixed point with the context at a `continue`, this
abstraction (the same in both contexts) failed to match itself because
`MakeMatcher.match_tavalues` doesn't handle ended projectors
("Could not find a matching abs in right environment", then "Could not match
the contexts", `InterpJoin.ml` line 1635).

We now match two ended loan projectors (resp. ended borrow projectors) when
they are equal (same marker, same content): they don't contain live borrows
nor loans, so there is nothing to match.

## Tests

- `tests/src/loop-ended-proj-loans.rs`.
- openmls: `PublicGroupDiff::apply_proposals` (`apply_proposals.rs` 88: the
  `filtered_by_type(..).next().and_then(..)` before the loop over the remove
  proposals) now translates.

## History

- 2026-11-16: created (openmls full extraction, triage 3 bucket h).
