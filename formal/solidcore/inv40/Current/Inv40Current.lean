import Inv40Thresholds

namespace Inv40.Current

abbrev Word := Fin (2^256)
abbrev UniverseId := Fin (2^248)

private def checkedAdd (x y : Nat) : Option Nat :=
  if x + y < 2^256 then some (x + y) else none

private def checkedSub (x y : Nat) : Option Nat :=
  if y ≤ x then some (x - y) else none

private def wordDiv (x y : Nat) : Option Nat :=
  if y = 0 then none else some (x / y)

private def wordMod (x y : Nat) : Option Nat :=
  if y = 0 then none else some (x % y)

/-- The token projection returns its stored theoretical supply on successful transport. -/
structure ChildToken where
  totalTheoreticalSupplyAttoRep : Word
  responds : Bool

def ChildToken.getTotalTheoreticalSupply (token : ChildToken) : Option Word :=
  if token.responds then some token.totalTheoreticalSupplyAttoRep else none

inductive ChildRead where
  | missing
  | registered (token : ChildToken)

/-- Logical storage reads and external call observations at one read snapshot. -/
structure Snapshot where
  genesisForkTime : Word
  externalGenesisSupply : Option Word
  burnedGenesis : Word
  frozenGenesisSupply : Word
  children : UniverseId → ChildRead

def maxGenesisSupply : Nat := 11_000_000 * 10^18

def readSupply (state : Snapshot) (id : UniverseId) : Option Nat := do
  if id.val = 0 && state.genesisForkTime.val = 0 then
    let externalSupply ← state.externalGenesisSupply
    if externalSupply.val ≤ maxGenesisSupply && state.burnedGenesis.val ≤ externalSupply.val then
      checkedSub externalSupply.val state.burnedGenesis.val
    else none
  else if id.val = 0 then
    some state.frozenGenesisSupply.val
  else
    match state.children id with
    | .missing => some 0
    | .registered token => token.getTotalTheoreticalSupply.map Fin.val

theorem freshGenesisRead (state : Snapshot) (externalSupply : Word)
    (fresh : state.genesisForkTime.val = 0)
    (response : state.externalGenesisSupply = some externalSupply)
    (capped : externalSupply.val ≤ maxGenesisSupply)
    (burned : state.burnedGenesis.val ≤ externalSupply.val) :
    readSupply state 0 = some (externalSupply.val - state.burnedGenesis.val) := by
  simp [readSupply, fresh, response, capped, burned, checkedSub]

theorem frozenGenesisRead (state : Snapshot) (frozen : state.genesisForkTime.val ≠ 0) :
    readSupply state 0 = some state.frozenGenesisSupply.val := by
  simp [readSupply, frozen]

theorem childRead (state : Snapshot) (id : UniverseId) (child : id.val ≠ 0) :
    readSupply state id = match state.children id with
      | .missing => some 0
      | .registered token => token.getTotalTheoreticalSupply.map Fin.val := by
  simp [readSupply, child]

theorem registeredChildRead (state : Snapshot) (id : UniverseId) (child : id.val ≠ 0)
    (registered : state.children id = .registered token) (response : token.responds = true) :
    readSupply state id = some token.totalTheoreticalSupplyAttoRep.val := by
  simp [childRead state id child, registered, ChildToken.getTotalTheoreticalSupply, response]

theorem supplyFits (state : Snapshot) (id : UniverseId) (read : readSupply state id = some s) :
    s < 2^256 := by
  unfold readSupply at read
  split at read
  · cases h : state.externalGenesisSupply with
    | none => simp [h] at read
    | some externalSupply =>
      simp only [h, bind, Option.bind] at read
      split at read
      · unfold checkedSub at read
        split at read
        · exact Nat.lt_of_le_of_lt (Option.some.inj read ▸ Nat.sub_le _ _) externalSupply.isLt
        · contradiction
      · contradiction
  · split at read
    · exact Option.some.inj read ▸ state.frozenGenesisSupply.isLt
    · cases h : state.children id with
      | missing =>
        rw [h] at read
        exact Option.some.inj read ▸ (by decide : 0 < 2^256)
      | registered token =>
        by_cases response : token.responds = true
        · simp only [h, ChildToken.getTotalTheoreticalSupply, response, ite_true,
            Option.map_some] at read
          exact Option.some.inj read ▸ token.totalTheoreticalSupplyAttoRep.isLt
        · simp [h, ChildToken.getTotalTheoreticalSupply, response] at read

/-- The private Solidity helper uses division and remainder followed by checked addition. -/
def forkThresholdAttoRep (s d : Nat) : Option Nat := do
  let q ← wordDiv s d
  let r ← wordMod s d
  checkedAdd q (if r = 0 then 0 else 1)

def getForkThresholdAttoRep (state : Snapshot) (id : UniverseId) (d : Word) : Option Nat := do
  let s ← readSupply state id
  forkThresholdAttoRep s d.val

/-- `SecurityPoolUtils.nonDecisionThresholdAttoRep`: division and remainder by two, then checked addition. -/
def nonDecisionThresholdAttoRep (t : Nat) : Option Nat := do
  let q ← wordDiv t 2
  let r ← wordMod t 2
  checkedAdd q r

/-- `SecurityPoolUtils.nonDecisionThresholdAttoRep(zoltar.getForkThresholdAttoRep(id))`, the
non-decision threshold that `QuestionLedger` and `SecurityPoolFactory` compute. -/
def nonDecisionOfFork (state : Snapshot) (id : UniverseId) (d : Word) : Option Nat := do
  let t ← getForkThresholdAttoRep state id d
  nonDecisionThresholdAttoRep t

private theorem forkFits (hs : s < 2^256) (hd : 0 < d) : fork s d < 2^256 := by
  apply Nat.lt_of_le_of_lt _ hs
  apply (fork_le s d s hd).mpr
  simpa using Nat.mul_le_mul_left s (show 1 ≤ d from hd)

theorem privateHelper (hs : s < 2^256) (hd : 0 < d) :
    forkThresholdAttoRep s d = some (fork s d) := by
  have fits := forkFits hs hd
  unfold fork at fits
  simp [forkThresholdAttoRep, wordDiv, wordMod, checkedAdd, Nat.ne_of_gt hd, fits, fork]

theorem getters (state : Snapshot) (id : UniverseId) (d : Word) (valid : 1 < d.val)
    (read : readSupply state id = some s) :
    getForkThresholdAttoRep state id d = some (fork s d.val) ∧
    nonDecisionOfFork state id d = some (fork s (2*d.val)) := by
  have pos : 0 < d.val := by omega
  have hs := supplyFits state id read
  have forkCall : getForkThresholdAttoRep state id d = some (fork s d.val) := by
    simp [getForkThresholdAttoRep, read, privateHelper hs pos]
  have fit := forkFits hs pos
  have halfFits : fork s d.val / 2 + fork s d.val % 2 < 2^256 := by omega
  refine ⟨forkCall, ?_⟩
  rw [← nonDecision_eq s d.val pos]
  simp [nonDecisionOfFork, nonDecisionThresholdAttoRep, forkCall, wordDiv, wordMod, checkedAdd, halfFits,
    nonDecision]

theorem ceilings (state : Snapshot) (id : UniverseId) (d : Word) (valid : 1 < d.val)
    (read : readSupply state id = some s) (k : Nat) :
    ((∃ t ≤ k, getForkThresholdAttoRep state id d = some t) ↔ s ≤ k * d.val) ∧
    ((∃ t ≤ k, nonDecisionOfFork state id d = some t) ↔ s ≤ k * (2*d.val)) := by
  have results := getters state id d valid read
  have forkCeil := fork_le s d.val k (by omega)
  have nonDecisionCeil := fork_le s (2*d.val) k (by omega)
  simp [results.1, results.2, forkCeil, nonDecisionCeil]

/-- At each comparison snapshot the same universe and divisor are used.
The observations specify the returned supplies for the hypothetical reductions. -/
theorem catalogue (snapshots : Nat → Snapshot) (id : UniverseId) (d : Word)
    (valid : 1 < d.val) (positive : 0 < s)
    (reads : ∀ loss ≤ s, readSupply (snapshots loss) id = some (s - loss)) :
    let forkAt := fun loss => getForkThresholdAttoRep (snapshots loss) id d
    let nonDecisionAt := fun loss => nonDecisionOfFork (snapshots loss) id d
    let step := fun (getter : Nat → Option Nat) (divisor : Nat) =>
      let delta := 1 + (s - 1) % divisor
      delta ≤ s ∧ getter delta = some (fork s divisor - 1) ∧
        ∀ loss < delta, getter loss = getter 0
    forkAt 0 = some (fork s d.val) ∧ nonDecisionAt 0 = some (fork s (2*d.val)) ∧
      step forkAt d.val ∧ step nonDecisionAt (2*d.val) := by
  have pos : 0 < d.val := by omega
  have calls := fun loss h => getters (snapshots loss) id d valid (reads loss h)
  have baseline := calls 0 (Nat.zero_le s)
  rw [Nat.sub_zero] at baseline
  refine ⟨baseline.1, baseline.2, ?_, ?_⟩
  · obtain ⟨fits, drop, unchanged⟩ := thresholdStep s d.val positive pos
    refine ⟨fits, (calls _ fits).1.trans (congrArg some (by omega)), ?_⟩
    intro loss smaller
    exact (calls loss (by omega)).1.trans ((congrArg some (unchanged loss smaller)).trans baseline.1.symm)
  · obtain ⟨fits, drop, unchanged⟩ := thresholdStep s (2*d.val) positive (by omega)
    refine ⟨fits, (calls _ fits).2.trans (congrArg some (by omega)), ?_⟩
    intro loss smaller
    exact (calls loss (by omega)).2.trans ((congrArg some (unchanged loss smaller)).trans baseline.2.symm)

end Inv40.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[``Inv40.Current.freshGenesisRead, ``Inv40.Current.frozenGenesisRead,
      ``Inv40.Current.childRead, ``Inv40.Current.registeredChildRead,
      ``Inv40.Current.privateHelper, ``Inv40.Current.getters,
      ``Inv40.Current.ceilings, ``Inv40.Current.catalogue] do
    for dependency in ← collectAxioms theoremName do
      unless allowed.contains dependency do
        throwError "Unexpected INV-40 axiom {dependency} in {theoremName}"
