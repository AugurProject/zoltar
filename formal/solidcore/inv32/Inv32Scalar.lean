import Inv32Guards
open SolidCore.Solidity.Source
namespace Inv32Scalar
/-- Values of word locals, by name. -/
abbrev Env := String → Option Nat
/-- Every local in the environment holds the same word in the runtime. -/
def Models (r : Runtime) (env : Env) := ∀ name v, env name = some v → r.lookupLocal? name = some (.word v)

/-- A lowered expression paired with an executable model of its word value and a proof that the
    model is sound. -/
structure Formula where
  /-- The lowered expression. -/
  core : Expr
  /-- Fuel required by the soundness proof. -/
  depth : Nat
  /-- Executable word value, given whether arithmetic is checked; `none` when the model does not
      apply. -/
  run : Bool → Env → Option Nat
  /-- Whenever the model succeeds in an environment that the runtime models, evaluating the
      expression with enough fuel yields that word without changing the runtime. -/
  sound : ∀ fuel ctx rt env v, depth ≤ fuel → Models rt env → run ctx.checked env = some v →
    Expr.evalFuel fuel ctx rt core = pure (.word v, rt)

/-- A word literal, reduced modulo `2^256`. -/
def literal (v : Nat) : Formula where
  core := .word v
  depth := 1
  run := fun _ _ => some (normWord v)
  sound fuel ctx rt env result enough _ hit := by
    cases fuel with
    | zero => contradiction
    | succ f => cases hit; rw [Expr.evalFuel]

/-- A read of a word local. -/
def localWord (name : String) : Formula where
  core := .var name
  depth := 1
  run := fun _ env => env name
  sound fuel ctx rt env result enough h hit := by
    cases fuel with
    | zero => contradiction
    | succ f => exact Inv32Guards.readWord _ _ _ _ _ (h _ _ hit)

/-- The word of a successful operation, or `none` for any other value or a revert. -/
def projectWord : Except RevertData Value → Option Nat
  | .ok (.word w) => some w
  | _ => none
private theorem projectSound {x : Except RevertData Value} (h : projectWord x = some w) :
    x = .ok (.word w) := by
  cases x with
  | error => contradiction
  | ok v => cases v <;> simp_all [projectWord]

private theorem bindOk {α β : Type} (v : α) (k : α → SolI β) : (pure v >>= k) = k v := rfl

/-- Apply a binary operator other than the short-circuiting Boolean ones to two formulas. -/
def binary (op : BinaryOp) (notAnd : op ≠ .boolAnd) (notOr : op ≠ .boolOr) (x y : Formula) : Formula where
  core := .binary op x.core y.core
  depth := max x.depth y.depth + 1
  run checked env := do
    let a ← x.run checked env
    let b ← y.run checked env
    projectWord (op.apply checked (.word a) (.word b))
  sound fuel ctx rt env v enough modeled hit := by
    cases fuel with
    | zero => omega
    | succ n =>
      cases a : x.run ctx.checked env <;> simp [a] at hit
      cases b : y.run ctx.checked env <;> simp [b] at hit
      exact Inv32Eval.binary _ _ _ _ notAnd notOr _ _ _ _ _
        (x.sound _ _ _ _ _ (by omega) modeled a) (y.sound _ _ _ _ _ (by omega) modeled b)
        (projectSound hit)

/-- Kind of unsigned integer cast. -/
inductive Cast
  /-- An explicit conversion, which truncates to the target size. -/
  | uint
  /-- A compiler cleanup cast, which rejects an out-of-range value under checked arithmetic and
      truncates it otherwise. -/
  | cleanup

/-- Convert a formula to an unsigned integer of the given size, as a conversion or cleanup cast. -/
def cast (kind : Cast) (size : Nat) (x : Formula) : Formula where
  core := .castOp (match kind with | .uint => .uintCast | .cleanup => .uintCleanup) size x.core
  depth := x.depth + 1
  run checked env := do
    let a ← x.run checked env
    projectWord (match kind with
      | .uint => uintCast? size (.word a)
      | .cleanup => uintCleanup? checked size (.word a))
  sound fuel ctx rt env v enough modeled hit := by
    cases fuel with
    | zero => omega
    | succ n =>
      cases a : x.run ctx.checked env <;> simp [a] at hit
      have child := x.sound n ctx rt env _ (by omega) modeled a
      have step := projectSound hit
      cases kind <;> dsimp only at step <;> rw [Expr.evalFuel, child] <;> simp only [bindOk] <;> rw [step] <;> rfl

end Inv32Scalar
