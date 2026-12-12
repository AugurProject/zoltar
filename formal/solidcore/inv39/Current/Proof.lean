import Lean
import Inv39Balances
import Inv39CurrentSource

namespace Inv39.Current

def wordLimit : Nat := 2^256

structure Token where
  theoretical : Nat
  circulating : Nat
  balances : Balances

def Token.supply (s : Token) : Supply := ⟨s.theoretical, s.circulating⟩

def Token.valid (s : Token) : Prop :=
  s.circulating = total s.balances ∧ s.circulating ≤ s.theoretical ∧ s.theoretical < wordLimit

def initialized (cap : Nat) : Token := ⟨cap, 0, []⟩

/-- Projection of a decoded token call. The selectors come from the compiled ABI.
Allowance, signature, and authorization checks may further restrict successful calls. -/
def motion (selector : Selector) (amount : Nat) : Change :=
  match selector with
  | .mint => .mint amount
  | .burn => .burn amount
  | _ => .unchanged

/-- Committed calls in the source-level storage projection. Reverted calls and
effects discarded by an enclosing revert have their own, state-identical case. -/
inductive Call : Token → Option Selector → Nat → Token → Prop where
  | mint {s : Token} {a v : Nat}
      (nonzero : a ≠ 0) (cap : s.circulating + v ≤ s.theoretical) :
      Call s (some .mint) v
        ⟨s.theoretical, s.circulating + v,
          setBalance a ((balance a s.balances + v) % wordLimit) s.balances⟩
  | burn {s : Token} {a v : Nat}
      (nonzero : a ≠ 0) (funded : v ≤ balance a s.balances) (checked : v ≤ s.theoretical) :
      Call s (some .burn) v
        ⟨s.theoretical - v, (wordLimit + s.circulating - v) % wordLimit,
          setBalance a (balance a s.balances - v) s.balances⟩
  | transfer {s : Token} {sel : Selector} {from_ to v : Nat}
      (kind : sel = .transfer ∨ sel = .transferFrom ∨
        sel = .transferWithAuthorization ∨ sel = .receiveWithAuthorization)
      (sender : from_ ≠ 0) (receiver : to ≠ 0) (funded : v ≤ balance from_ s.balances) :
      Call s (some sel) v
        (let debit := setBalance from_ (balance from_ s.balances - v) s.balances
         ⟨s.theoretical, s.circulating, setBalance to ((balance to debit + v) % wordLimit) debit⟩)
  | frame (s : Token) (sel : Selector)
      (pureSupply : sel ∈ framingSelectors) : Call s (some sel) 0 s
  | reverted (s : Token) : Call s none 0 s

def change (selector : Option Selector) (amount : Nat) : Change :=
  (selector.map (fun sel => motion sel amount)).getD .unchanged

theorem callRefines {s t : Token} {sel : Option Selector} {v : Nat}
    (call : Call s sel v t) (valid : s.valid) :
    (change sel v).apply s.supply = some t.supply ∧ t.valid := by
  obtain ⟨issued, solvent, fit⟩ := valid
  cases call with
  | mint nz cap =>
    rename_i a
    have credit := balanceLE a s.balances
    have creditFit : balance a s.balances + v < wordLimit := by omega
    simp [change, motion, Change.apply, Token.supply, Token.valid, cap,
      Nat.mod_eq_of_lt creditFit, Inv39.mint, ← issued, fit]
  | burn nz funded checked =>
    have fundedTotal : v ≤ s.circulating := by rw [issued]; exact Nat.le_trans funded (balanceLE _ _)
    have noWrap : (wordLimit + s.circulating - v) % wordLimit = s.circulating - v := by
      rw [show wordLimit + s.circulating - v = (s.circulating - v) + wordLimit by omega,
        Nat.add_mod_right, Nat.mod_eq_of_lt (by omega)]
    simp [change, motion, Change.apply, Token.supply, Token.valid, fundedTotal,
      noWrap, Inv39.burn _ _ _ funded, ← issued]
    omega
  | transfer kind sender receiver funded =>
    rename_i sel from_ to
    let debit := setBalance from_ (balance from_ s.balances - v) s.balances
    have funds := balanceLE from_ s.balances
    have debitTotal : total debit = total s.balances - v := Inv39.burn _ _ _ funded
    have debitBound := balanceLE to debit
    have creditFit : balance to debit + v < wordLimit := by omega
    have validMove : (Token.mk s.theoretical s.circulating (move from_ to v s.balances)).valid := by
      simp only [Token.valid, movePreserves _ _ _ _ funded]
      exact ⟨issued, solvent, fit⟩
    refine ⟨?_, ?_⟩
    · obtain rfl | rfl | rfl | rfl := kind <;> rfl
    · simpa only [move, debit, Nat.mod_eq_of_lt creditFit] using validMove
  | frame sel h =>
    have same : motion sel 0 = .unchanged := by
      cases sel <;> simp_all [framingSelectors, motion]
    exact ⟨by simp [change, same, Change.apply], issued, solvent, fit⟩
  | reverted => exact ⟨rfl, issued, solvent, fit⟩

theorem burnLowersBoth {s t : Token} {v : Nat}
    (run : Call s (some .burn) v t) (valid : s.valid) :
    t.theoretical = s.theoretical - v ∧ t.circulating = s.circulating - v ∧
    t.theoretical - t.circulating = s.theoretical - s.circulating := by
  have step := (callRefines run valid).1
  cases run with
  | burn _ funded _ =>
    have enough : v ≤ s.circulating := valid.1 ▸ Nat.le_trans funded (balanceLE _ _)
    have eq := Option.some.inj (by
      simpa only [change, motion, Option.map_some, Option.getD_some, Change.apply, Token.supply, ite_eq_left enough] using step :
      some (Supply.mk (s.theoretical - v) (s.circulating - v)) = some (Supply.mk _ _))
    have circ := congrArg Supply.circulating eq
    dsimp at circ ⊢
    rw [← circ]
    have := valid.2.1
    omega
  | transfer kind _ _ _ => simp at kind
  | frame _ h => simp [framingSelectors] at h

theorem transferPreservesBoth {s t : Token} {sel : Selector} {v : Nat}
    (kind : sel = .transfer ∨ sel = .transferFrom ∨
      sel = .transferWithAuthorization ∨ sel = .receiveWithAuthorization)
    (run : Call s (some sel) v t) (valid : s.valid) : t.supply = s.supply := by
  have step := (callRefines run valid).1
  obtain rfl | rfl | rfl | rfl := kind <;>
    simpa [change, motion, Change.apply, eq_comm] using step

/-- Single-address lifecycle projected from committed Zoltar deployments and
token calls. CREATE2 success is available only in the vacant state. The
initializer target is the creation result and no untrusted call intervenes. -/
inductive Frame : Option Token → Option Token → Option Selector → Nat → Prop where
  | deploy (cap : Nat) (fit : cap < wordLimit) :
      Frame none (some (initialized cap)) (some .initialize) cap
  | call {s t : Token} {sel v} : Call s sel v t → Frame (some s) (some t) sel v
  | vacant : Frame none none none 0

def successfulMint (sel : Option Selector) (amount : Nat) : Option Nat :=
  if sel = some .mint then some amount else none

inductive History : Option Token → Option Token → List (Option Selector × Nat) → Prop where
  | nil (s : Option Token) : History s s []
  | cons {s t u sel v tail} :
      Frame s t sel v → History t u tail → History s u ((sel, v) :: tail)

theorem initializedHistory {s : Token} {t : Option Token} {entries}
    (h : History (some s) t entries) :
    ∀ e ∈ entries, e.1 ≠ some .initialize := by
  generalize hs : (some s : Option Token) = start at h
  induction h generalizing s with
  | nil => simp
  | cons step tail ih =>
    subst hs
    cases step with
    | call run =>
      have later := ih rfl
      refine fun e mem => ?_
      rcases List.mem_cons.mp mem with rfl | mem
      · cases run with
        | transfer kind _ _ _ => obtain rfl | rfl | rfl | rfl := kind <;> simp
        | frame sel framed => cases sel <;> simp_all [framingSelectors]
        | mint | burn | reverted => simp
      · exact later e mem

def entryChange (e : Option Selector × Nat) := change e.1 e.2

theorem initializedFold {s t : Token} {entries}
    (h : History (some s) (some t) entries) (valid : s.valid) :
    (entries.map entryChange).foldlM (fun acc ch => ch.apply acc) s.supply = some t.supply := by
  generalize hs : (some s : Option Token) = start at h
  generalize ht : (some t : Option Token) = finish at h
  induction h generalizing s with
  | nil => rw [← hs] at ht; cases ht; rfl
  | cons step tail ih =>
    subst hs
    cases step with
    | call run =>
      obtain ⟨refines, valid'⟩ := callRefines run valid
      simpa [entryChange, List.foldlM, refines] using ih valid' rfl ht

theorem mintSum (entries : List (Option Selector × Nat)) :
    (entries.filterMap (fun e => successfulMint e.1 e.2)).sum =
      ((entries.map entryChange).map Change.minted).sum := by
  induction entries with
  | nil => rfl
  | cons e tail ih =>
    simp only [List.map_map] at ih ⊢
    obtain ⟨sel, v⟩ := e
    cases sel with
    | none => simpa [successfulMint, entryChange, change, Change.minted] using ih
    | some sel =>
      cases sel <;> simp [successfulMint, entryChange, change, motion, Change.minted, Function.comp_def] at ih ⊢ <;> omega

theorem headroom {cap : Nat} {t : Token} {entries}
    (fit : cap < wordLimit) (h : History (some (initialized cap)) (some t) entries) :
    t.theoretical - t.circulating =
      cap - (entries.filterMap (fun e => successfulMint e.1 e.2)).sum ∧
    (entries.filterMap (fun e => successfulMint e.1 e.2)).sum ≤ cap := by
  have valid : (initialized cap).valid := ⟨rfl, Nat.zero_le _, fit⟩
  rw [mintSum]
  simpa [initialized, Token.supply] using
    accountingHistory cap 0 (initialized cap).supply t.supply (entries.map entryChange)
      (by simp [initialized, Token.supply]) valid.2.1 (initializedFold h valid)

theorem canonicalChild {t : Token} {entries} (h : History none (some t) entries) :
    ∃ (before after : List (Option Selector × Nat)) (cap : Nat),
      entries = before ++ [(some .initialize, cap)] ++ after ∧
      (∀ e ∈ before, e.1 = none) ∧ (∀ e ∈ after, e.1 ≠ some .initialize) ∧
      t.theoretical - t.circulating =
        cap - (entries.filterMap (fun e => successfulMint e.1 e.2)).sum ∧
      (entries.filterMap (fun e => successfulMint e.1 e.2)).sum ≤ cap := by
  generalize hs : (none : Option Token) = start at h
  generalize ht : (some t : Option Token) = finish at h
  induction h with
  | nil => rw [← hs] at ht; cases ht
  | cons step tail ih =>
    subst hs
    cases step with
    | deploy =>
      refine ⟨[], _, _, rfl, by simp, initializedHistory (ht ▸ tail), ?_⟩
      simpa [successfulMint] using headroom ‹_ < wordLimit› (ht ▸ tail)
    | vacant =>
      obtain ⟨before, after, cap, eq, vacant, unique, books⟩ := ih rfl ht
      exact ⟨(none, 0) :: before, after, cap, by simp [eq], by simpa using vacant, unique,
        by simpa [successfulMint] using books⟩

#print axioms canonicalChild
#print axioms burnLowersBoth
#print axioms transferPreservesBoth
end Inv39.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[``Inv39.Current.canonicalChild, ``Inv39.Current.burnLowersBoth,
      ``Inv39.Current.transferPreservesBoth] do
    for dependency in ← collectAxioms theoremName do
      unless allowed.contains dependency do
        throwError "Unexpected axiom {dependency} in {theoremName}"
