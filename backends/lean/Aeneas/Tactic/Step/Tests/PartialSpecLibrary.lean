module
import Aeneas.Std.Scalar
import Aeneas.Std.Slice
import Aeneas.Tactic.Step

/-!
# Tests: library operations stated with `partialSpec`

Panicking library operations are specified with `partialSpec`, so that:
- `step` uses them with the no-panic condition as a hypothesis to discharge;
- `vcgen` proves partial correctness (`⊤`) without any precondition;
- the success postcondition also implies the no-panic condition.
-/

namespace Aeneas.Std.PartialSpecLibraryTests

open Aeneas Aeneas.Std RustM Aeneas.Std.WP

set_option experimental.vcgen true

open Aeneas.WP.Notations in
example (x y : U32) (h : y.val ≠ 0) : x / y ⦃ z => z.val = x.val / y.val ⦄ := by
  step*

section
open _root_.Std.WP

example (x y : U32) : ⦃ True ⦄ (x / y) ⦃ fun z => z.val = x.val / y.val; ⊤ ⦄ := by
  vcgen <;> simp_all

example (x y : U32) : ⦃ True ⦄ (x + y) ⦃ fun z => z.val = x.val + y.val; ⊤ ⦄ := by
  vcgen <;> simp_all

/-- The success postcondition of `Slice.update` yields the bounds check. -/
example (s : Slice U8) (i : Usize) (v : U8) :
    ⦃ True ⦄ s.update i v ⦃ fun ns => i.val < s.length ∧ ns.length = s.length; ⊤ ⦄ := by
  vcgen <;> simp_all

example (b : Bool) : ⦃ True ⦄ massert b ⦃ fun _ => b; ⊤ ⦄ := by
  vcgen <;> simp_all

end

/- ## Universe polymorphism

The converted lemmas keep upstream's universe-polymorphic binders: they apply to slices and arrays
whose elements live in `Type 1` (here `Type` itself), and `step` uses them there. -/

open Aeneas.WP.Notations in
example (s : Slice Type) (n : Usize) (h : n.val ≤ s.length) :
    core.slice.Slice.split_at s n ⦃ s0 s1 => s0.length = n.val ∧ s1.length + n.val = s.length ⦄ := by
  step*

example := @Array.index_SliceIndexRangeUsizeSlice.step Type
example := @Array.index_mut_SliceIndexRangeUsizeSlice.step Type
example := @Array.index_mut_SliceIndexRangeToUsizeSlice Type
example := @Array.index_mut_SliceIndexRangeFromUsizeSlice Type
example := @core.slice.Slice.split_at.spec Type
example := @core.slice.Slice.split_at_mut.spec Type

end Aeneas.Std.PartialSpecLibraryTests
