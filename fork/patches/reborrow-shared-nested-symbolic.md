# reborrow-shared-nested-symbolic

## Summary

Before evaluating a `match` (and before loops/joins),
`InterpJoin.reborrow_ashared_loans` reborrows the shared values borrowed from
frozen (input) abstractions: `abs0 { SL l s0 }, x -> SB l` becomes
`abs0 { SL l s0 }, abs2 { SB l, SL l' s1 }, x -> SB l'`, where `s1` is a
*fresh* symbolic value (`let s1 = s0` in the synthesis). When `s0` contains
borrows (nested borrows below a shared borrow: `p : &Option<&u32>`, `&NodeType<'a>`
whose variants hold references), `s1` had no projector for its borrows:
expanding them created shared borrows without any loan in the context, and
dereferencing them failed with "Unreachable" (`InterpBorrowsCore.lookup_loan`,
line 644). Minimal repro: `fn f(p: &Option<&u32>) -> u32 { match p { Some(y) => **y, None => 0 } }`.

Fix: in `mk_value_with_fresh_sids_no_shared_loans`, a symbolic value whose type
contains borrows and no region of the reborrowed abstraction (so its type is
unchanged by the region substitution) keeps its id instead of being
refreshed. Both shared values are then the same symbolic value: expanding it
expands every occurrence and the projectors of the input abstractions, so the
loans of the nested borrows are found. This is what the shared value is (the
same immutable value), so the translation is unchanged in meaning (no
`let s1 = s0` binding for these values).

Not fixed:
- the nested borrows belong to the same region as the abstraction
  (`&'a Option<&'a u32>`): the type changes, the value is still refreshed and
  the lookup still fails ("Unreachable", line 644);
- when the branches are *joined* afterwards, the join destructures the shared
  values of the abstractions, which now contain borrows: not supported
  (`destructure_abs`); the "Unreachable" there (`InterpBorrows.list_values`)
  is replaced by "Nested borrows are not supported yet: borrow inside a shared
  value in a region abstraction".

## Tests

- `tests/src/reborrow-shared-nested-symbolic.rs` (3 functions; all failed with
  "Unreachable" before).
- openmls (`openmls::treesync::diff` slice, which pulls `treesync::hashes`):
  `diff.rs` 743/752 (`verify_parent_hashes` closures) and `hashes.rs` 163
  (`NodeType::tls_serialize`) are translated; `hashes.rs` 147
  (`NodeType::tls_serialized_len`, join after the match) now fails with the
  nested-borrows message above.

## History

- 2026-11-16: created (openmls full extraction, triage 2).
