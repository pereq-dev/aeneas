module
import Aeneas.Std.Scalar
import Aeneas.Std.WPMathlib
import Aeneas.Tactic.Step

/-!
# Tests: Lean's triple notation and aeneas's postfix notation

Under `open Aeneas` and `open _root_.Std.WP`, Lean's triples `⦃ P ⦄ x ⦃ Q ⦄` and aeneas's postfix
notation `x ⦃ r => … ⦄` are both active, and must both parse.
-/

namespace TripleNotationTests

open Aeneas Aeneas.Std RustM

def f (x : Nat) : RustM Nat := ok x

section Lean
open _root_.Std.WP

example : ⦃ True ⦄ f 1 ⦃ fun r => r = 1 ⦄ := by simp [RustM.triple_iff_wp, f]
example : ⦃ True ⦄ f 1 ⦃ fun r => r = 1; ⊤ ⦄ := by simp [RustM.triple_iff_wp, f]
example (x : RustM Nat) (hx : x = ok 1) : ⦃ True ⦄ x ⦃ fun r => r = 1 ⦄ := by
  simp [RustM.triple_iff_wp, hx]
example (n : Nat) : n = 1 → ⦃ True ⦄ f n ⦃ fun r => r = 1 ⦄ := by
  simp +contextual [RustM.triple_iff_wp, f]
example (b : Bool) : ⦃ True ⦄ (if b then f 1 else f 2) ⦃ fun r => r ≤ 2 ⦄ := by
  cases b <;> simp [RustM.triple_iff_wp, f]
example : ⦃ True ⦄ (do let a ← f 1; f a) ⦃ fun r => r = 1 ⦄ := by
  simp [RustM.triple_iff_wp, f]

/-! A triple is printed in the notation, and the printed text parses back. -/

/-- info: ⦃ True ⦄ f 1 ⦃ fun r => r = 1 ⦄ : Prop -/
#guard_msgs in
#check ⦃ True ⦄ f 1 ⦃ fun r => r = 1 ⦄

example : (⦃ True ⦄ f 1 ⦃ fun r => r = 1 ⦄) = Triple (f 1) True (fun r => r = 1) Lean.Order.bot := rfl

/-! `⊥` and `⊤` are Mathlib's here; `simp` normalizes them to Lean's and clears the slots. -/

example (e : Error) : ¬ mayFail e (⊥ : RustM.EPosts) := by simp
example : ¬ mayDiverge (⊥ : RustM.EPosts) := by simp
example (e : Error) : mayFail e (⊤ : RustM.EPosts) := by simp
example : mayDiverge (⊤ : RustM.EPosts) := by simp
example : (⊥ : RustM.EPosts) = Bot.bot := rfl
example : ⦃ True ⦄ (fail .panic : RustM Nat) ⦃ fun _ => False; ⊤ ⦄ := by simp [RustM.triple_iff_wp]
example : ¬ ⦃ True ⦄ (fail .panic : RustM Nat) ⦃ fun _ => True; ⊥ ⦄ := by
  simp [RustM.triple_iff_wp]

example : (⊥ : Prop) ↔ False := by simp
example : (Lean.Order.bot : Prop) ↔ False := by simp
example : (⊤ : Prop) := by simp
example : (Lean.Order.top : Prop) := by simp

end Lean

section Postfix
open _root_.Std.WP

example : f 1 ⦃ r => r = 1 ⦄ := by simp [f]
example : f 1 ⦃ r => r = 1 ⦄div := by simp [f]

/-- info: f 1 ⦃ r => r = 1 ⦄ : Prop -/
#guard_msgs in
#check f 1 ⦃ r => r = 1 ⦄

/-! A postcondition that is not a `fun` is printed with a binder, since the notation needs one. -/

/-- info: fun Q => f 1 ⦃ r => Q r ⦄ : (ℕ → Prop) → Prop -/
#guard_msgs in
#check fun Q : Nat → Prop => WP.spec (f 1) Q

/-! The two notations in one statement. -/

example (Q : Nat → Prop) (h : f 1 ⦃ r => Q r ⦄) : ⦃ True ⦄ f 1 ⦃ Q ⦄ := by
  simpa [RustM.triple_iff_wp, f] using h
example (Q : Nat → Prop) (h : f 1 ⦃ r => Q r ⦄) : ⦃ f 1 ⦃ r => Q r ⦄ ⦄ f 1 ⦃ fun r => Q r; ⊤ ⦄ :=
  ⟨fun _ => by simpa [f] using h⟩

/-! The program of a triple may be an unparenthesised `if`. -/

example (b : Bool) : ⦃ True ⦄ if b then f 1 else f 2 ⦃ fun r => r ≤ 2 ⦄ := by
  cases b <;> simp [RustM.triple_iff_wp, f]

end Postfix

end TripleNotationTests
