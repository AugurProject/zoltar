import QuoteRead

set_option autoImplicit false

namespace Inv54.PrefixExecution

open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage
open SolidCore.Solidity.Source hiding Word

/-- At each test, the cursor frame contains the two IDs and the accumulator.
The target and accumulator live in the enclosing function frame. -/
def cursorFrame (state : State) (target cursor : Id) (lots : Nat) : Runtime :=
  { Runtime.ofState state with
    locals := [[("id", .word cursor.toNat)], [], [("target", .word target.toNat), ("lots", .word lots)]] }

structure LoopCode where
  table : FunctionTable
  context : Context
  test : Expr
  body : Stmt

def isEarlier (state : State) (target cursor : Id) : Prop :=
  Inv51.precedes
    (target.toNat, price mappingBase (stateMemory state) target, 0)
    (cursor.toNat, price mappingBase (stateMemory state) cursor, 0)

noncomputable instance (state : State) (target cursor : Id) :
    Decidable (isEarlier state target cursor) := Classical.propDecidable _

/-- The arithmetic performed by one right branch, in Solidity's order. -/
def rightLots (state : State) (cursor : Id) (lots : Nat) : Option Nat :=
  (add256 (rawLots mappingBase (stateMemory state) (leftId mappingBase (stateMemory state) cursor))
    (bidWeight mappingBase (stateMemory state) cursor)).bind (add256 lots)

/-- A local interface for discharging the two executable parts of one loop
iteration. The equal test exits without reading the body. The body equations
include scope cleanup after evaluating the comparator and branch. -/
structure LoopSteps (code : LoopCode) (state : State) (overhead : Nat) : Prop where
  test (target cursor : Id) (lots : Nat) :
    Expr.eval code.context (cursorFrame state target cursor lots) code.test =
      pure (.word (boolWord (cursor != target)), cursorFrame state target cursor lots)
  left (fuel : Nat) (target cursor : Id) (lots : Nat) :
    overhead ≤ fuel → lots < 2^256 → cursor ≠ target → isEarlier state target cursor →
    Stmt.eval fuel code.table code.context (cursorFrame state target cursor lots) code.body =
      pure (.normal (cursorFrame state target (leftId mappingBase (stateMemory state) cursor) lots))
  right (fuel : Nat) (target cursor : Id) (lots nextLots : Nat) :
    overhead ≤ fuel → cursor ≠ target → ¬ isEarlier state target cursor →
    rightLots state cursor lots = some nextLots →
    Stmt.eval fuel code.table code.context (cursorFrame state target cursor lots) code.body =
      pure (.normal (cursorFrame state target (rightId mappingBase (stateMemory state) cursor) nextLots))

private theorem add_success {a b sum : Nat} (h : add256 a b = some sum) :
    sum = a + b ∧ sum < 2^256 := by
  unfold add256 at h
  split at h
  · obtain rfl := Option.some.inj h
    exact ⟨rfl, by assumption⟩
  · contradiction

private theorem rightLots_bound {state : State} {cursor : Id} {lots nextLots : Nat}
    (h : rightLots state cursor lots = some nextLots) : nextLots < 2^256 := by
  unfold rightLots at h
  cases success : add256 _ _ with
  | none => rw [success] at h; contradiction
  | some _ => rw [success] at h; exact (add_success h).2

/-- A successful recursive search determines the exact interpreter exit frame
and the final checked sum. Each modeled test consumes one interpreter loop
fuel unit, with a fixed budget reserved for the largest loop-body branch. -/
theorem loop_of_run {code : LoopCode} {state : State} {overhead : Nat}
    (steps : LoopSteps code state overhead) (target : Id)
    (depth fuel : Nat) (cursor : Id) (lots ahead : Nat)
    (enough : depth + overhead ≤ fuel) (fits : lots < 2^256)
    (found : run mappingBase (stateMemory state) target depth cursor lots = some ahead) :
    ∃ exitLots,
      Stmt.evalWhile fuel code.table code.context (cursorFrame state target cursor lots)
        code.test code.body = pure (.normal (cursorFrame state target target exitLots)) ∧
      add256 exitLots (rawLots mappingBase (stateMemory state)
        (leftId mappingBase (stateMemory state) target)) = some ahead := by
  induction depth generalizing fuel cursor lots with
  | zero => simp [run] at found
  | succ depth ih =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      rw [Stmt.evalWhile, steps.test]
      by_cases same : cursor = target
      · subst cursor
        rw [show (target != target) = false by simp]
        exact ⟨lots, rfl, by simpa only [run, ite_eq_left rfl] using found⟩
      · have testTrue : (cursor != target) = true := by simpa using same
        rw [testTrue]
        change ∃ exitLots, (do
          match ← Stmt.eval fuel code.table code.context (cursorFrame state target cursor lots) code.body with
          | .normal next | .continued next => Stmt.evalWhile fuel code.table code.context next code.test code.body
          | .broke next => pure (.normal next)
          | other => pure other) = pure (.normal (cursorFrame state target target exitLots)) ∧
          add256 exitLots (rawLots mappingBase (stateMemory state)
            (leftId mappingBase (stateMemory state) target)) = some ahead
        by_cases earlier : isEarlier state target cursor
        · rw [steps.left fuel target cursor lots (by omega) fits same earlier]
          have next : run mappingBase (stateMemory state) target depth
              (leftId mappingBase (stateMemory state) cursor) lots = some ahead := by
            simpa only [run, ite_eq_right same, ite_eq_left (show Inv51.precedes _ _ from earlier)] using found
          exact ih fuel _ lots (by omega) fits next
        · have next : (rightLots state cursor lots).bind
              (run mappingBase (stateMemory state) target depth
                (rightId mappingBase (stateMemory state) cursor)) = some ahead := by
            rw [run, ite_eq_right same] at found
            unfold isEarlier at earlier
            rw [ite_eq_right earlier] at found
            simpa only [rightLots, Option.bind_assoc] using found
          cases updated : rightLots state cursor lots with
          | none => simp [updated] at next
          | some nextLots =>
            rw [updated] at next
            rw [steps.right fuel target cursor lots nextLots (by omega) same earlier updated]
            exact ih fuel _ nextLots (by omega) (rightLots_bound updated) next

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.loop_of_run
