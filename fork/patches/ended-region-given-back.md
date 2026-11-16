# ended-region-given-back

## Summary

`let mut s = v.as_slice(); let r = f(&mut s); drop(v)` with `f<R>(&mut R)`
(`R = &[u8]`): ending the shared loan of `v` ends the abstraction of the
`&'a mut &'b [u8]` argument, which gives back a fresh symbolic value
`s@4 : &'b [u8]` into `s`, then ends the region `'b` in the same cascade.
`end_proj_loans_symbolic` leaves the symbolic value in the concrete
environment (its borrows are there), so before the next statement the greedy
expansion tried to expand a reference whose region has ended ("Internal error",
`InterpExpansion.expand_symbolic_value_borrow`, the `ended_regions` sanity
check).

`InterpExpansion.greedy_expand_symbolics_with_borrows`: a symbolic reference
whose region has ended is replaced with ⊥ instead of being expanded. This is
what we get when the reference is expanded before its region ends (ending the
borrow replaces it with ⊥): the reference is dead, any later use is an error.

## Tests

- `tests/src/ended-region-given-back.rs`.
- openmls: `PrivateMessageIn::sender_data` and `PrivateMessageIn::decrypt`
  (`T::tls_deserialize(&mut bytes.as_slice())` in tail position, the temporary
  slice outlives the drop of `bytes`).

## History

- 2026-11-16: created (openmls full extraction).
