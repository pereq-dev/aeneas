# assert-concrete

## Summary

`eval_assertion` evaluated the operand, then, when its value was a concrete
boolean, called `eval_assertion_concrete`, which evaluated it a second time. For
`debug_assert!(false)` (`_4 = const false; assert(move _4 == true)`) the second
evaluation read the moved local: "There should be no bottoms in the value". We
now use the value of the first evaluation.

## Tests

- `tests/src/assert-concrete.rs`.
- openmls `run4.llbc`: the 3 "There should be no bottoms in the value" are gone.

## History

- 2026-11-16: created (openmls full extraction).
