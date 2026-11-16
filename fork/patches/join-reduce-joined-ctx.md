# join-reduce-joined-ctx

## Summary

Joins after a branching (`InterpStatements.eval_switch_with_join`): the
contexts resulting from the branches are matched with the joined context by
`InterpJoin.match_ctx_with_target`, which first *reduces* them
(`reduce_ctx`, which merges the non-fixed region abstractions linked by
borrows/loans). The joined context however was not reduced: the join collapse
doesn't touch the abstractions without markers, i.e., the abstractions which are
the same in all the branches. When such abstractions were modified since the
context before the branching (`ctx0`), for instance because some of their
borrow projections were ended by `simplify_dummy_values_useless_abs`, they are
not fixed for the match: they got merged in the branch context but not in the
joined context, and the match failed ("Could not match the contexts",
`InterpJoin.ml` line 1621).

Typical source pattern (openmls `SecretTree`): `if self.get(i)?.is_none() { .. }`
after a previous `self.get(..)?.is_some()` whose abstractions are still in the
context, with some function calls in the branches.

We now reduce the joined context right after the join, with the same fixed
abstractions/dummy variables as the matches (computed from `ctx0`). The output
abstractions of the join are computed afterwards, so merged abstractions are
handled like the other abstractions introduced by the join.

## Tests

- `tests/src/join-reduce-joined-ctx.rs`.
- openmls: `SecretTree::initialize_sender_ratchets` (`tree/secret_tree.rs`
  288) and `SecretTree::prepare_decryption` (413), together with the source
  patch `c2-secret-tree-helpers.patch` (the other failures of these functions
  are avoided by moving code to helper functions).

## History

- 2026-11-16: created (openmls full extraction, triage 2).
