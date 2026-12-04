import Inv32Arithmetic
import Inv32Assign
open SolidCore.Solidity.Source Inv32Scalar
namespace Inv32Actions
/-- The word stored in a local variable, or `none` when the local is missing or not a word. -/
def locals (r : Runtime) (name : String) : Option Nat := do
  let .word v ← r.lookupLocal? name | none
  return v

private theorem lookup (r : Runtime) (name : String) (v : Nat) (h : locals r name = some v) :
    r.lookupLocal? name = some (.word v) := by
  cases k : r.lookupLocal? name with
  | none => simp [locals,k] at h
  | some val => cases val <;> simp_all [locals]

/-- A lowered statement paired with an executable model of its effect on the runtime and a proof
    that the model is sound. -/
structure Action where
  /-- The lowered statement. -/
  core : Stmt
  /-- Fuel required by the soundness proof. -/
  depth : Nat
  /-- Executable effect on the runtime, given whether arithmetic is checked; `none` when the model
      does not apply. -/
  run : Bool → Runtime → Option Runtime
  /-- Whenever the model succeeds, evaluating the statement with enough fuel ends normally in the
      runtime that the model produced. -/
  sound : ∀ n t c r next, depth ≤ n → run c.checked r = some next →
    Stmt.eval n t c r core = pure (.normal next)

theorem evalFormula (e : Formula) (c : Context) (r : Runtime) (v : Nat)
    (size : e.depth ≤ e.core.orderFuel+1)
    (h : e.run c.checked (locals r) = some v) :
    Expr.eval c r e.core = pure (.word v,r) :=
  e.sound _ _ _ _ _ size (lookup r) h

/-- Assign a cast of a formula to an existing local. -/
def writeCast (name : String) (kind : Cast) (width : Nat) (e : Formula)
    (size : (cast kind width e).depth ≤ (cast kind width e).core.orderFuel + 1) : Action where
  core := .assign (.var name) (cast kind width e).core
  depth := 1
  run checked r := do
    let _ ← locals r name
    let v ← (cast kind width e).run checked (locals r)
    r.assignLocal? name (.word v)
  sound n t c r next enough hit := by
    cases n with
    | zero => contradiction
    | succ n =>
      cases b : locals r name <;> simp only [b] at hit
      case none => contradiction
      cases a : (cast kind width e).run c.checked (locals r) <;> simp only [a] at hit
      case none => contradiction
      exact Inv32Assign.scalarCast _ _ _ _ _ _ _ _ _ _ _ (lookup _ _ _ b)
        (evalFormula _ c r _ size a) hit

/-- The empty statement, which leaves the runtime unchanged. -/
def noop : Action where
  core := .skip
  depth := 1
  run _ r := some r
  sound n t c r next enough h := by cases n <;> cases h <;> first | contradiction | rw [Stmt.eval]

/-- Declare a `uint256` local initialized to its zero default. -/
def declareZero (name : String) : Action where
  core := .varDecl .uint256 name none
  depth := 1
  run _ r := some (r.declareLocal name Ty.uint256.defaultValue)
  sound n t c r next enough h := by cases n <;> cases h <;> first | contradiction | rw [Stmt.eval]

/-- Run an action inside an `unchecked` block, so its arithmetic wraps. -/
def unchecked (a : Action) : Action where
  core := .unchecked a.core
  depth := a.depth+1
  run _ r := a.run false r
  sound n t c r next enough h := by
    cases n with
    | zero => omega
    | succ n => rw [Stmt.eval]; exact a.sound _ _ _ _ _ (by omega) h

private theorem pb {α β : Type} (a : α) (k : α → SolI β) : pure a >>= k = k a := rfl

/-- Run actions in order, stopping with `none` at the first one whose model fails. -/
def runList (checked : Bool) (r : Runtime) : List Action → Option Runtime
  | [] => some r
  | a :: rest => (a.run checked r).bind (fun next => runList checked next rest)

/-- Fuel that suffices for every action in a list. -/
def listDepth : List Action → Nat
  | [] => 0
  | a :: rest => max a.depth (listDepth rest)

theorem runList_sound (as : List Action) (n : Nat) (t : FunctionTable) (c : Context) (r next : Runtime)
    (enough : listDepth as ≤ n) (done : runList c.checked r as = some next) :
    Stmt.evalList n t c r (as.map Action.core) = pure (.normal next) := by
  induction as generalizing r with
  | nil => cases done; rw [List.map_nil, Stmt.evalList]
  | cons a rest ih =>
    simp only [listDepth, max_le_iff] at enough
    cases h : a.run c.checked r <;> simp [runList,h] at done
    rw [List.map_cons,Stmt.evalList, a.sound _ _ _ _ _ enough.1 h]
    simp only [pb]
    exact ih _ enough.2 done

/-- Run actions in a fresh scope, which is discarded afterwards. -/
def block (as : List Action) : Action where
  core := .block (as.map Action.core)
  depth := listDepth as + 1
  run checked r := (runList checked r.pushScope as).map Runtime.popScope
  sound n t c r next enough hit := by
    cases n with
    | zero => omega
    | succ n =>
      cases h : runList c.checked r.pushScope as <;> simp [h] at hit
      rw [Stmt.eval]; dsimp only
      rw [runList_sound _ _ _ _ _ _ (by omega) h]
      subst next
      rfl

end Inv32Actions
