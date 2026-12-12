import SolidCore.Solidity.Interpreter
open SolidCore.Solidity.Source
open EvmCompiler.Simulation

namespace Inv48.NoRawReturn

/-- Raw-byte returns come only from native inline-Yul `return`. -/
def raw : Result → Bool
  | .rawReturned .. => true
  | _ => false

/-- No completed branch of the interaction tree ends in a raw-byte return. -/
def NoRaw (tree : SolI Result) : Prop :=
  ∀ trace out, Interaction.Executes tree trace (.ok out) → raw out = false

mutual
/-- The statement contains no native inline-Yul block. -/
def yulFree : Stmt → Bool
  | .inlineYul .. => false
  | .block ss => yulFreeList ss
  | .captureReturn _ s | .checked s | .unchecked s | .whileLoop _ s | .doWhile s _ => yulFree s
  | .ifElse _ a b => yulFree a && yulFree b
  | .switch _ cs d => yulFreeCases cs && yulFreeOpt d
  | .forLoop i _ p b => yulFree i && yulFree p && yulFree b
  | .tryExternalCall _ _ _ _ _ _ _ _ _ body cs => yulFree body && yulFreeClauses cs
  | .tryContractCreate _ _ _ _ _ _ body cs => yulFree body && yulFreeClauses cs
  | _ => true
def yulFreeList : List Stmt → Bool
  | [] => true
  | s :: rest => yulFree s && yulFreeList rest
def yulFreeCases : List (Word × Stmt) → Bool
  | [] => true
  | (_, s) :: rest => yulFree s && yulFreeCases rest
def yulFreeOpt : Option Stmt → Bool
  | none => true
  | some s => yulFree s
def yulFreeClauses : List TryCatchClause → Bool
  | [] => true
  | .clause _ _ s :: rest => yulFree s && yulFreeClauses rest
end

/-- Every function in the table is free of native inline Yul. -/
def TableFree (table : FunctionTable) : Prop := ∀ fn ∈ table, yulFree fn.body = true

theorem tableFreeOf {table : FunctionTable} (h : table.all (fun fn => yulFree fn.body) = true) :
    TableFree table := fun fn mem => List.all_eq_true.mp h fn mem

theorem pureNoRaw {x : Result} (h : raw x = false) : NoRaw (pure x) := by
  intro trace out run; cases run; exact h

theorem throwNoRaw (e : SolidityFailure) : NoRaw (throw e) := by
  intro trace out run; cases run

theorem bindNoRaw {α : Type} (a : SolI α) (k : α → SolI Result) (h : ∀ x, NoRaw (k x)) :
    NoRaw (a >>= k) := by
  intro trace out run
  rcases Interaction.Executes.bind_cases run with ⟨err,h1,_⟩ | ⟨v,_,_,_,_,last⟩
  · cases h1
  · exact h v _ _ last

theorem bindNoRawR (a : SolI Result) (k : Result → SolI Result) (ha : NoRaw a)
    (h : ∀ x, raw x = false → NoRaw (k x)) : NoRaw (a >>= k) := by
  intro trace out run
  rcases Interaction.Executes.bind_cases run with ⟨err,h1,_⟩ | ⟨v,_,_,_,first,last⟩
  · cases h1
  · exact h v (ha _ _ first) _ _ last

theorem lookupMem {table : FunctionTable} {name : String} {fn : InternalFunction}
    (h : table.lookup? name = some fn) : fn ∈ table := List.mem_of_find?_eq_some h

theorem lookupByIdMem {table : FunctionTable} {id : Word} {fn : InternalFunction}
    (h : table.lookupById? id = some fn) : fn ∈ table := List.mem_of_find?_eq_some h

theorem switchFree : ∀ (w : Word) (cs : List (Word × Stmt)) (b : Stmt),
    yulFreeCases cs = true → Stmt.findSwitchBranch? w cs = some b → yulFree b = true
  | _, [], _, _, h => by simp [Stmt.findSwitchBranch?, Stmt.findSwitchCase?] at h
  | w, (label, s) :: rest, b, hf, h => by
    simp only [yulFreeCases, Bool.and_eq_true] at hf
    simp only [Stmt.findSwitchBranch?, Stmt.findSwitchCase?] at h
    split at h
    · simp only [Option.map_some, Option.some.injEq] at h; subst h; exact hf.1
    · exact switchFree w rest b hf.2 h

theorem selectFree (pick : List TryCatchClause → Option (List BindingDecl × Stmt))
    (nil : pick [] = none)
    (step : ∀ c rest, pick (c :: rest) = pick rest ∨
      ∃ n ps s, c = .clause n ps s ∧ pick (c :: rest) = some (ps, s)) :
    ∀ cs ps b, yulFreeClauses cs = true → pick cs = some (ps, b) → yulFree b = true
  | [], _, _, _, h => by rw [nil] at h; cases h
  | c :: rest, ps, b, hf, h => by
    obtain ⟨n, ps', s⟩ := c
    simp only [yulFreeClauses, Bool.and_eq_true] at hf
    rcases step (.clause n ps' s) rest with e | ⟨n', ps'', s', ec, e⟩
    · rw [e] at h; exact selectFree pick nil step rest ps b hf.2 h
    · cases ec; rw [e] at h; cases h; exact hf.1

theorem matchFree (raw : List Byte) (cs : List TryCatchClause) (fr : Frame) (b : Stmt)
    (hf : yulFreeClauses cs = true) (h : TryCatchClause.findMatch? raw cs = some (fr, b)) :
    yulFree b = true := by
  have err := selectFree TryCatchClause.errorClause? rfl (by
    intro c rest; obtain ⟨n, ps, s⟩ := c
    cases n with
    | none => left; rfl
    | some nm =>
      by_cases e : nm = "Error"
      · subst e; right; exact ⟨_, _, _, rfl, rfl⟩
      · left; simp [TryCatchClause.errorClause?, e]) cs
  have pan := selectFree TryCatchClause.panicClause? rfl (by
    intro c rest; obtain ⟨n, ps, s⟩ := c
    cases n with
    | none => left; rfl
    | some nm =>
      by_cases e : nm = "Panic"
      · subst e; right; exact ⟨_, _, _, rfl, rfl⟩
      · left; simp [TryCatchClause.panicClause?, e]) cs
  have all := selectFree TryCatchClause.catchAllClause? rfl (by
    intro c rest; obtain ⟨n, ps, s⟩ := c
    cases n with
    | none => right; exact ⟨_, _, _, rfl, rfl⟩
    | some nm => left; rfl) cs
  unfold TryCatchClause.findMatch? at h
  simp only [Option.bind_eq_bind] at h
  split at h
  · rename_i heq
    split at heq <;> (try simp only [Option.bind_eq_some_iff, Option.some.injEq] at heq)
    · obtain ⟨⟨ps, body⟩, hp, _, _, _, _, e⟩ := heq; cases h; cases e; exact err _ _ hf hp
    · obtain ⟨⟨ps, body⟩, hp, _, _, _, _, e⟩ := heq; cases h; cases e; exact pan _ _ hf hp
    · cases heq
  · simp only [Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨⟨ps, body⟩, hp, _, _, e⟩ := h; cases e; exact all _ _ hf hp

theorem evalListOf (fuel : Nat) (table : FunctionTable) (c : Context)
    (h : ∀ r s, yulFree s = true → NoRaw (Stmt.eval fuel table c r s)) :
    ∀ ss r, yulFreeList ss = true → NoRaw (Stmt.evalList fuel table c r ss) := by
  intro ss
  induction ss with
  | nil => intro r _; rw [Stmt.evalList]; exact pureNoRaw rfl
  | cons s rest ih =>
    intro r free
    simp only [yulFreeList, Bool.and_eq_true] at free
    rw [Stmt.evalList]
    apply bindNoRawR _ _ (h r s free.1)
    intro x hx
    cases x <;> first | exact ih _ free.2 | exact pureNoRaw hx


theorem rawMap (f : Runtime → Runtime) (x : Result) : raw (x.mapRuntime f) = raw x := by
  cases x <;> rfl

theorem mapNoRaw (f : Runtime → Runtime) (t : SolI Result) (h : NoRaw t) :
    NoRaw (t >>= fun result => pure (result.mapRuntime f)) := by
  apply bindNoRawR _ _ h
  intro x hx
  cases x <;> first | exact pureNoRaw rfl | exact pureNoRaw hx

theorem finishNoRaw (fn : InternalFunction) (targets : List String) (saved : LocalEnv) (result : Result)
    (h : raw result = false) : NoRaw (internalCallFinish fn targets saved result) := by
  cases result <;> simp only [internalCallFinish, raw] at h ⊢
  all_goals repeat' (first | contradiction | exact pureNoRaw rfl | split | (unfold internalCallAssign))

set_option hygiene false in
macro "noraw" : tactic => `(tactic| repeat' (first
  | exact throwNoRaw _
  | exact pureNoRaw rfl
  | exact pureNoRaw (by assumption)
  | exact pureNoRaw ((rawMap _ _).trans (by assumption))
  | contradiction
  | exact finishNoRaw _ _ _ _ (by assumption)
  | (refine E _ _ _ ?_; assumption)
  | (refine L _ _ _ ?_; assumption)
  | (refine W _ _ _ _ ?_; assumption)
  | (refine D _ _ _ _ ?_; assumption)
  | (refine F _ _ _ _ _ ?_ ?_ <;> assumption)
  | (apply E; apply switchFree _ _ _ (by assumption) (by assumption))
  | (apply bindNoRawR; (apply E; first | assumption | (apply tf; apply lookupMem; assumption) |
      (apply tf; apply lookupByIdMem; assumption) |
      (apply matchFree _ _ _ _ (by assumption) (by assumption)) |
      (apply switchFree _ _ _ (by assumption) (by assumption))); intro _ _)
  | (apply bindNoRawR; (apply L; assumption); intro _ _)
  | (apply bindNoRawR; (apply W; assumption); intro _ _)
  | (apply bindNoRawR; (apply D; assumption); intro _ _)
  | (apply bindNoRawR; (apply F <;> assumption); intro _ _)
  | (apply bindNoRaw; intro _)
  | split
  | dsimp only))

-- One inversion per statement constructor of the full PR3 evaluator. The shared
-- conjunction splitting is a no-op for constructors without nested statements.
set_option maxHeartbeats 40000000 in
set_option linter.unusedTactic false in
theorem evalStep (table : FunctionTable) (tf : TableFree table) (n : Nat)
    (E : ∀ c r s, yulFree s = true → NoRaw (Stmt.eval n table c r s))
    (W : ∀ c r cond body, yulFree body = true → NoRaw (Stmt.evalWhile n table c r cond body))
    (D : ∀ c r body cond, yulFree body = true → NoRaw (Stmt.evalDoWhile n table c r body cond))
    (F : ∀ c r cond post body, yulFree post = true → yulFree body = true →
      NoRaw (Stmt.evalFor n table c r cond post body))
    (c : Context) (r : Runtime) (s : Stmt) (hs : yulFree s = true) :
    NoRaw (Stmt.eval (n+1) table c r s) := by
  have L : ∀ c r ss, yulFreeList ss = true → NoRaw (Stmt.evalList n table c r ss) :=
    fun c r ss h => evalListOf n table c (E c) ss r h
  cases s <;> simp only [yulFree, Bool.and_eq_true] at hs <;>
    (try obtain ⟨h1, h2⟩ := hs) <;> (try obtain ⟨h3, h4⟩ := h2) <;> (try obtain ⟨h5, h6⟩ := h1) <;>
    rw [Stmt.eval]
  all_goals noraw

theorem main (table : FunctionTable) (tf : TableFree table) : ∀ n,
    (∀ c r s, yulFree s = true → NoRaw (Stmt.eval n table c r s)) ∧
    (∀ c r cond body, yulFree body = true → NoRaw (Stmt.evalWhile n table c r cond body)) ∧
    (∀ c r body cond, yulFree body = true → NoRaw (Stmt.evalDoWhile n table c r body cond)) ∧
    (∀ c r cond post body, yulFree post = true → yulFree body = true →
      NoRaw (Stmt.evalFor n table c r cond post body))
  | 0 => by
    refine ⟨?_, ?_, ?_, ?_⟩ <;> intros <;>
      first | (rw [Stmt.eval]; exact throwNoRaw _) | (rw [Stmt.evalWhile]; exact throwNoRaw _) |
        (rw [Stmt.evalDoWhile]; exact throwNoRaw _) | (rw [Stmt.evalFor]; exact throwNoRaw _)
  | n+1 => by
    obtain ⟨E, W, D, F⟩ := main table tf n
    have L : ∀ c r ss, yulFreeList ss = true → NoRaw (Stmt.evalList n table c r ss) :=
      fun c r ss h => evalListOf n table c (E c) ss r h
    refine ⟨fun c r s hs => evalStep table tf n E W D F c r s hs, ?_, ?_, ?_⟩
    · intro c r cond body hb; rw [Stmt.evalWhile]; noraw
    · intro c r body cond hb; rw [Stmt.evalDoWhile]; noraw
    · intro c r cond post body hp hb; rw [Stmt.evalFor]; noraw

/-- With an inline-Yul-free function table, no evaluation of an inline-Yul-free
statement ends in a raw-byte return. -/
theorem eval (table : FunctionTable) (tf : TableFree table) (fuel : Nat) (c : Context) (r : Runtime)
    (s : Stmt) (hs : yulFree s = true) : NoRaw (Stmt.eval fuel table c r s) :=
  (main table tf fuel).1 c r s hs

#print axioms eval

end Inv48.NoRawReturn
