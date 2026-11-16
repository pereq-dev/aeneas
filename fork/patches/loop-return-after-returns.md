# loop-return-after-returns

## Summary

`PrePasses.update_loops`, transformation 2 (a loop containing both a `break`
and an early `return`, e.g. a `for` loop with a `?`): the statements after the
loop, up to the final `return`, are moved inside the loop (in place of the
breaks), and the loop's returns become breaks. When these moved statements
themselves contained returns (in the branches of an `if`, e.g.
`if cond { return Err(..) }` after the loop), those returns stayed inside the
loop body and the symbolic execution failed with "Unexpected return"
(`InterpLoops.ml`).

We now also replace those returns with `break 0` (not diving into inner
loops). This is correct for the same reason as the rest of the
transformation: the return value is already written to the return variable,
and the loop is followed by a `return`.

## Tests

- `tests/src/loop-return-after-returns.rs`.
- openmls: `LeafNodeConstraints::check` (`treesync/node/leaf_node.rs` 172),
  the 1 error from `InterpLoops.ml` line 169 in run 5.

## History

- 2026-11-16: created (openmls full extraction, triage 2).
