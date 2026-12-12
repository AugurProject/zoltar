import Lean

namespace Inv27Current

abbrev D : Nat := 10000000
abbrev M : Nat := 2^256 - 1
abbrev scale : Nat := 10^18
abbrev fundedCap : Nat := (2^128 - 1) * scale

def liquidation (p e : Nat) : Nat := p * D / (D + e)
def conservative (p e : Nat) : Nat := (p * D + (D - e - 1)) / (D - e)

def Domain (p e : Nat) : Prop :=
  e < D ∧ p ≤ fundedCap ∧ p * D ≤ M ∧ p ≤ M * (D - e) / D

theorem domain (p e : Nat) (bounded : p ≤ fundedCap) (valid : e < D) : Domain p e := by
  have scaled := Nat.le_trans (Nat.mul_le_mul_right D bounded) (by decide : fundedCap * D ≤ M)
  have room := Nat.le_mul_of_pos_right M (by omega : 0 < D - e)
  exact ⟨valid, bounded, scaled, (Nat.le_div_iff_mul_le (by decide : 0 < D)).mpr
    (Nat.le_trans scaled room)⟩

/-- The callback's uint256 words come from the same uint128 fields as the stored getter. -/
structure GameAmounts where
  collateral : Fin (2^128)
  rep : Fin (2^128)

def raw (a : GameAmounts) : Nat := a.rep.val * scale / a.collateral.val

structure Config where
  floor : Nat
  uncertainty : Nat
  positiveFloor : 0 < floor
  validUncertainty : uncertainty < D

-- Extra is the nonnegative ceiling-divided exposure on a successful checked addition.
def Profitable (cfg : Config) (a : GameAmounts) (extra : Nat) : Prop :=
  cfg.floor + extra ≤ a.collateral.val

theorem funded (cfg : Config) (a : GameAmounts) (extra : Nat)
    (profit : Profitable cfg a extra) :
    0 < a.collateral.val ∧ a.rep.val * scale ≤ M ∧ Domain (raw a) cfg.uncertainty := by
  have repBound : a.rep.val ≤ 2^128 - 1 := by have := a.rep.isLt; omega
  have numerator := Nat.mul_le_mul_right scale repBound
  have floorPositive := cfg.positiveFloor
  unfold Profitable at profit
  exact ⟨by omega, Nat.le_trans numerator (by decide : fundedCap ≤ M),
    domain _ _ (Nat.le_trans (Nat.div_le_self _ _) numerator) cfg.validUncertainty⟩

inductive Ingress where
  | callback (oracleCaller matchingId registeredEscrow : Prop) (amounts : GameAmounts)
  | recovery (knownPending settled : Prop) (amounts : GameAmounts)

def Ingress.authenticated : Ingress → Prop
  | .callback oracleCaller matchingId registeredEscrow _ =>
      oracleCaller ∧ matchingId ∧ registeredEscrow
  | .recovery knownPending settled _ => knownPending ∧ settled

def Ingress.amounts : Ingress → GameAmounts
  | .callback _ _ _ a | .recovery _ _ a => a

structure Cache where
  price : Nat
  timestamp : Nat

def initial : Cache := ⟨0, 0⟩

structure Receipt where
  price : Nat
  conservativePrice : Nat
  liquidationPrice : Nat

def bounds (cfg : Config) (p : Nat) : Receipt :=
  ⟨p, conservative p cfg.uncertainty, liquidation p cfg.uncertainty⟩

/-- Prices enter the projected trace only through committed canonical completions.
    Stuttering includes failed or reverted transactions and equal-time completions. -/
inductive Step (cfg : Config) : Cache → Cache → Option Receipt → Prop where
  | unchanged (s : Cache) : Step cfg s s none
  | canonical (s : Cache) (input : Ingress) (extra timestamp : Nat)
      (auth : input.authenticated) (profit : Profitable cfg input.amounts extra)
      (newer : s.timestamp < timestamp) :
      Step cfg s ⟨raw input.amounts, timestamp⟩ (some (bounds cfg (raw input.amounts)))

inductive Reachable (cfg : Config) : Cache → Prop where
  | start : Reachable cfg initial
  | next {s t receipt} : Reachable cfg s → Step cfg s t receipt → Reachable cfg t

theorem cacheDomain (cfg : Config) (s : Cache) (reachable : Reachable cfg s) :
    Domain s.price cfg.uncertainty := by
  induction reachable with
  | start => exact domain 0 _ (Nat.zero_le _) cfg.validUncertainty
  | next _ step ih =>
    cases step with
    | unchanged => exact ih
    | canonical input extra _ _ profit _ => exact (funded cfg input.amounts extra profit).2.2

theorem resultFits (p e : Nat) (inside : Domain p e) :
    conservative p e ≤ M ∧ liquidation p e ≤ M := by
  obtain ⟨valid, _, scaled, cap⟩ := inside
  have positive : 0 < D - e := by omega
  have numerator := (Nat.le_div_iff_mul_le (by decide : 0 < D)).mp cap
  constructor
  · apply Nat.le_of_lt_succ
    apply (Nat.div_lt_iff_lt_mul positive).mpr
    rw [Nat.succ_mul]
    omega
  · exact Nat.le_trans (Nat.div_le_self _ _) scaled

theorem cachedReads (cfg : Config) (s : Cache) (reachable : Reachable cfg s) :
    Domain s.price cfg.uncertainty ∧ (bounds cfg s.price).conservativePrice ≤ M ∧
      (bounds cfg s.price).liquidationPrice ≤ M :=
  ⟨cacheDomain cfg s reachable, resultFits _ _ (cacheDomain cfg s reachable)⟩

theorem zeroDefault (cfg : Config) :
    Domain initial.price cfg.uncertainty ∧ bounds cfg initial.price = ⟨0, 0, 0⟩ := by
  have positive : 0 < D - cfg.uncertainty := by have := cfg.validUncertainty; omega
  exact ⟨cacheDomain cfg initial .start, by
    simp [initial, bounds, conservative, liquidation, Nat.div_eq_of_lt (by omega : D - cfg.uncertainty - 1 < D - cfg.uncertainty)]⟩

theorem reportAuthorization (cfg : Config) (stored : GameAmounts) (extra : Nat)
    (profit : Profitable cfg stored extra) :
    Domain (raw stored) cfg.uncertainty ∧ conservative (raw stored) cfg.uncertainty ≤ M :=
  let inside := (funded cfg stored extra profit).2.2
  ⟨inside, (resultFits _ _ inside).1⟩

theorem capitalAcceptance (cfg : Config) {s t : Cache} {receipt : Receipt}
    (step : Step cfg s t (some receipt)) :
    receipt = bounds cfg t.price ∧ Domain receipt.price cfg.uncertainty := by
  cases step with
  | canonical input extra _ _ profit _ =>
    exact ⟨rfl, (funded cfg input.amounts extra profit).2.2⟩

/-- A successful capital callback stores the delivered fields. Other committed
    steps preserve the selected ledger's price words. -/
def storeReceipt (ledger : Receipt) : Option Receipt → Receipt
  | none => ledger
  | some delivered => ⟨delivered.price, delivered.conservativePrice, delivered.liquidationPrice⟩

inductive LedgerHistory (cfg : Config) : Cache → Receipt → Prop where
  | start : LedgerHistory cfg initial ⟨0, 0, 0⟩
  | next {s t ledger delivered} : LedgerHistory cfg s ledger →
      Step cfg s t delivered → LedgerHistory cfg t (storeReceipt ledger delivered)

theorem ledgerReads (cfg : Config) {s ledger} (history : LedgerHistory cfg s ledger) :
    ledger = bounds cfg s.price := by
  induction history with
  | start => exact (zeroDefault cfg).2.symm
  | next _ step ih =>
    cases step with
    | unchanged => exact ih
    | canonical => rfl

end Inv27Current

open Lean in
run_cmd
  for theoremName in #[``Inv27Current.funded, ``Inv27Current.cachedReads, ``Inv27Current.zeroDefault,
      ``Inv27Current.reportAuthorization, ``Inv27Current.capitalAcceptance, ``Inv27Current.ledgerReads] do
    for dependency in ← collectAxioms theoremName do
      unless #[``propext, ``Quot.sound, ``Classical.choice].contains dependency do
        throwError "Unexpected INV-27 axiom {dependency}"
