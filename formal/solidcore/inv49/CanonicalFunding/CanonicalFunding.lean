import Inv49FundingHistory
import CanonicalRescue
import FactoryHistory

set_option autoImplicit false

namespace Inv49.CanonicalFunding

open FundingHistory
open Inv64.CanonicalRescue (TokenState maxWord transferFrom transferFrom_success writeBalance)
open Inv39.FactoryHistory (Factory Child History Entry)

def ceiling (entries : List (Nat × Nat)) (deadline : Nat) : Option Nat :=
  ((entries.find? fun entry => deadline < entry.1).map Prod.snd)

/-- A maturity tick is one greater than the stored ceiling key. -/
theorem ceiling_append (entries : List (Nat × Nat)) (deadline tick owner : Nat) :
    ceiling (entries ++ [(tick, owner)]) deadline =
      (ceiling entries deadline).or (if deadline < tick then some owner else none) := by
  induction entries with
  | nil => by_cases hit : deadline < tick <;> simp [ceiling, hit]
  | cons entry rest ih =>
    by_cases hit : deadline < entry.1 <;> simp_all [ceiling]

/-- Root-indexed question pointers and immutable question snapshots. -/
structure ReporterStorage where
  pointer : Key → Nat
  snapshot : Nat → Question
  lastId : Nat
  history : Nat → List (Nat × Nat)
  claims : Key → Nat → Nat

def ReporterStorage.project (s : ReporterStorage) : ReporterState :=
  ⟨fun k => s.snapshot (s.pointer k), fun u => ceiling (s.history u), s.claims⟩

def ReporterStorage.mature (s : ReporterStorage) (owner tick : Nat) (append : Bool) :
    ReporterStorage :=
  { s with history := fun u =>
      if append = true ∧ u = owner then s.history u ++ [(tick, u)] else s.history u }

theorem mature_project (s : ReporterStorage) (u tick : Nat) (append : Bool) :
    (s.mature u tick append).project = freeze s.project u tick append := by
  have hc : (s.mature u tick append).project.checkpoint =
      (freeze s.project u tick append).checkpoint := by
    funext v d
    by_cases h : append = true ∧ v = u
    · simp only [ReporterStorage.mature, ReporterStorage.project, freeze, h, ite_true,
        ceiling_append, true_and]
      rcases h with ⟨_, rfl⟩
      cases ceiling (s.history v) d <;> rfl
    · have h' : ¬ (append = true ∧ v = u ∧ d < tick) := fun ⟨a,b,_⟩ => h ⟨a,b⟩
      simp only [ReporterStorage.mature, ReporterStorage.project, freeze, h, h', ite_false]
      cases ceiling (s.history v) d <;> rfl
  change ReporterState.mk _ (s.mature u tick append).project.checkpoint _ =
    ReporterState.mk _ (freeze s.project u tick append).checkpoint _
  rw [hc]
  rfl

def ReporterStorage.publish (s : ReporterStorage) (key : Key) (q : Question) :
    ReporterStorage :=
  { s with lastId := s.lastId + 1
           pointer := fun k => if k = key then s.lastId + 1 else s.pointer k
           snapshot := fun id => if id = s.lastId + 1 then q else s.snapshot id }

theorem publish_project (s : ReporterStorage) (key : Key) (q : Question)
    (allocated : ∀ k, s.pointer k ≤ s.lastId) :
    (s.publish key q).project =
      { s.project with questions := fun k => if k = key then q else s.project.questions k } := by
  have h : (s.publish key q).project.questions =
      (fun k => if k = key then q else s.project.questions k) := by
    funext k
    have old : s.pointer k ≠ s.lastId + 1 := by have := allocated k; omega
    by_cases eq : k = key <;> simp [ReporterStorage.project, ReporterStorage.publish, eq, old]
  change ReporterState.mk (s.publish key q).project.questions _ _ = ReporterState.mk _ _ _
  rw [h]
  rfl

def ReporterStorage.trigger (s : ReporterStorage) (key : Key) (threshold divisor : Nat) :
    ReporterStorage :=
  let q := s.project.questions key
  s.publish key { q with balance := Source.funded q.balance threshold - Source.haircut threshold divisor
                         haircutPaid := true }

def ReporterStorage.final (s : ReporterStorage) (key : Key) (threshold divisor : Nat)
    (clocks : Clocks) : ReporterStorage :=
  let live := s.mature key.1 clocks.liveTick clocks.liveAppend
  (live.trigger key threshold divisor).mature key.1 clocks.sealTick clocks.sealAppend

theorem final_project (s : ReporterStorage) (key : Key) (threshold divisor : Nat)
    (clocks : Clocks) (allocated : ∀ k, s.pointer k ≤ s.lastId) :
    (s.final key threshold divisor clocks).project =
      freeze (writeTrigger (freeze s.project key.1 clocks.liveTick clocks.liveAppend)
        key threshold divisor) key.1 clocks.sealTick clocks.sealAppend := by
  unfold ReporterStorage.final ReporterStorage.trigger
  rw [mature_project, publish_project, mature_project]
  · rfl
  · exact allocated

def tokenView (child : Child) (allowance : Nat → Nat → Nat) : TokenState :=
  ⟨fun a => Inv39.balance a child.token.balances, allowance, child.token.circulating⟩

def pull (s : TokenState) (payer reporter shortfall : Nat) : Option TokenState :=
  if shortfall = 0 then some s else transferFrom s reporter payer reporter shortfall

def approve (s : TokenState) (reporter zoltar amount : Nat) : TokenState :=
  { s with allowance := fun owner spender =>
      if owner = reporter ∧ spender = zoltar then amount else s.allowance owner spender }

structure Rep where
  erc20 : TokenState
  theoretical : Nat

def Rep.pull (s : Rep) (payer reporter shortfall : Nat) : Option Rep :=
  (CanonicalFunding.pull s.erc20 payer reporter shortfall).map fun moved => { s with erc20 := moved }

def Rep.approve (s : Rep) (reporter zoltar amount : Nat) : Rep :=
  { s with erc20 := CanonicalFunding.approve s.erc20 reporter zoltar amount }

def Rep.burn (s : Rep) (reporter amount : Nat) : Rep :=
  { erc20 := { s.erc20 with
               balanceOf := writeBalance s.erc20.balanceOf reporter (s.erc20.balanceOf reporter - amount)
               totalSupply := s.erc20.totalSupply - amount }
    theoretical := s.theoretical - amount }

def Rep.seal (s : Rep) (reporter zoltar remaining : Nat) : Rep :=
  if remaining = 0 then s else (s.approve reporter zoltar remaining).burn reporter remaining

def opening (s : ReporterStorage) (child : Child) (allowance : Nat → Nat → Nat)
    (thresholdDivisor burnDivisor : Nat) : Opening :=
  ⟨s.project, fun _ => child.token.theoretical, thresholdDivisor, burnDivisor,
   fun _ => (tokenView child allowance).balanceOf⟩

def amountDue (s : ReporterStorage) (key : Key) (clocks : Clocks) (threshold : Nat) : Nat :=
  threshold - ((s.mature key.1 clocks.liveTick clocks.liveAppend).project.questions key).balance

/-- The observations are from one successful canonical call. Live inventory is
    the current book's live amount after maturity at the first seal. -/
structure CommittedChildFunding (route : Route) (call : Call) (clocks : Clocks)
    (s : ReporterStorage) (factory : Factory) (child : Child) (entries : List Entry)
    (registryToken : Nat → Nat) (allowance : Nat → Nat → Nat)
    (thresholdDivisor burnDivisor liveInventory : Nat) (moved : Rep) : Prop where
  history : History factory none entries (some child)
  authenticated : Authenticated route call.forker call.ledger
  registryKey : (route.ledgerAt call.ledger).key.1 = factory.key
  registryRead : registryToken factory.key = child.installation.target
  distinct : call.caller ≠ route.reporter
  reporterNonzero : route.reporter ≠ 0
  thresholdDivisorPositive : 0 < thresholdDivisor
  burnDivisorPositive : 0 < burnDivisor
  thresholdPositive : 0 < thresholdAt child.token.theoretical thresholdDivisor
  allocated : ∀ k, s.pointer k ≤ s.lastId
  live : let k := (route.ledgerAt call.ledger).key
    let r := (s.mature k.1 clocks.liveTick clocks.liveAppend).project
    (r.questions k).deadline = 0 ∨ r.checkpoint k.1 (r.questions k).deadline = none
  escrowPositive : 0 < (s.project.questions (route.ledgerAt call.ledger).key).balance
  movedOk : let key := (route.ledgerAt call.ledger).key
    let threshold := thresholdAt child.token.theoretical thresholdDivisor
    (Rep.mk (tokenView child allowance) child.token.theoretical).pull call.caller route.reporter
      (amountDue s key clocks threshold) = some moved
  burnFunded : thresholdAt child.token.theoretical thresholdDivisor ≤ moved.erc20.balanceOf route.reporter
  sealCovered : let t := thresholdAt child.token.theoretical thresholdDivisor
    t - t / burnDivisor ≤ liveInventory
  sealFunded : let t := thresholdAt child.token.theoretical thresholdDivisor
    liveInventory - (t - t / burnDivisor) ≤ moved.erc20.balanceOf route.reporter - t

private theorem pairBound (balances : Inv39.Balances) {payer reporter : Nat}
    (distinct : payer ≠ reporter) :
    Inv39.balance payer balances + Inv39.balance reporter balances ≤ Inv39.total balances := by
  induction balances with
  | nil => simp [Inv39.balance, Inv39.total]
  | cons p tail ih =>
    by_cases hp : p.1 = payer
    ·
      simp [Inv39.balance, Inv39.total, hp, distinct] at ih ⊢
      omega
    · by_cases hr : p.1 = reporter <;>
        simp [Inv39.balance, Inv39.total, hp, hr, Ne.symm distinct] at ih ⊢ <;> omega

private theorem pull_effect {s t : Rep} {payer reporter due : Nat}
    (distinct : payer ≠ reporter)
    (pair : s.erc20.balanceOf payer + s.erc20.balanceOf reporter ≤ s.erc20.totalSupply)
    (fits : s.erc20.totalSupply ≤ maxWord)
    (run : s.pull payer reporter due = some t) :
    t.theoretical = s.theoretical ∧ t.erc20.totalSupply = s.erc20.totalSupply ∧
    t.erc20.balanceOf payer + due = s.erc20.balanceOf payer ∧
    t.erc20.balanceOf reporter = s.erc20.balanceOf reporter + due ∧
    t.erc20.allowance payer reporter =
      (if s.erc20.allowance payer reporter < maxWord then s.erc20.allowance payer reporter - due
       else s.erc20.allowance payer reporter) := by
  unfold Rep.pull pull at run
  split at run
  next zero =>
    simp at run
    subst t
    simp [zero]
  next =>
    cases h : transferFrom s.erc20 reporter payer reporter due with
    | none => simp [h] at run
    | some paid =>
      simp [h] at run
      subst t
      obtain ⟨debit, credit, supply, allowance, _, _⟩ := transferFrom_success distinct pair fits h
      exact ⟨rfl, supply, debit, credit, allowance⟩

theorem successful {route : Route} {call : Call} {clocks : Clocks}
    {s : ReporterStorage} {factory : Factory} {child : Child} {entries : List Entry}
    {registryToken : Nat → Nat} {allowance : Nat → Nat → Nat}
    {thresholdDivisor burnDivisor liveInventory : Nat} {moved : Rep}
    (commit : CommittedChildFunding route call clocks s factory child entries registryToken
      allowance thresholdDivisor burnDivisor liveInventory moved) :
    let key := (route.ledgerAt call.ledger).key
    let T := thresholdAt child.token.theoretical thresholdDivisor
    let e := readBalance s.project key
    let due := T - e
    let reporter := route.reporter
    let zoltar := factory.address
    let approved := moved.approve reporter zoltar T
    let nativeThreshold := thresholdAt approved.theoretical thresholdDivisor
    let remaining := liveInventory - (nativeThreshold - nativeThreshold / burnDivisor)
    let finalRep := (approved.burn reporter nativeThreshold).seal reporter zoltar remaining
    let finalReporter := (s.final key T burnDivisor clocks).project
    key.1 ≠ 0 ∧ registryToken key.1 = factory.creationAddress ∧
    0 < e ∧ amountDue s key clocks T = due ∧
    (execute route (opening s child allowance thresholdDivisor burnDivisor)
      call clocks approved.theoretical).transfers =
        (if due = 0 then [] else [(call.caller, due)]) ∧
    approved.erc20.allowance reporter zoltar = T ∧
    approved.theoretical = child.token.theoretical ∧
    nativeThreshold = T ∧
    approved.erc20.totalSupply = child.token.circulating ∧
    moved.erc20.balanceOf reporter = (tokenView child allowance).balanceOf reporter + due ∧
    finalRep.erc20.balanceOf call.caller + due = (tokenView child allowance).balanceOf call.caller ∧
    finalRep.erc20.allowance call.caller reporter =
      (if allowance call.caller reporter < maxWord then allowance call.caller reporter - due
       else allowance call.caller reporter) ∧
    finalRep.erc20.balanceOf reporter + T + remaining = moved.erc20.balanceOf reporter ∧
    finalRep.erc20.allowance reporter zoltar = (if remaining = 0 then T else remaining) ∧
    finalRep.theoretical = child.token.theoretical - T - remaining ∧
    finalRep.erc20.totalSupply = child.token.circulating - T - remaining ∧
    T - T / burnDivisor + remaining = liveInventory ∧
    finalReporter.claims = s.project.claims ∧
    readBalance finalReporter key = max e T - T / burnDivisor ∧
    (finalReporter.questions key).haircutPaid = true ∧
    (∀ other, other ≠ key →
      finalReporter.questions other = s.project.questions other ∧
      readBalance finalReporter other = readBalance s.project other) := by
  dsimp only
  let key := (route.ledgerAt call.ledger).key
  let T := thresholdAt child.token.theoretical thresholdDivisor
  let op := opening s child allowance thresholdDivisor burnDivisor
  have valid := Inv39.FactoryHistory.validAtPrefix commit.history
  have installed := (Inv39.FactoryHistory.committedChild commit.history).1
  have pair : (tokenView child allowance).balanceOf call.caller +
      (tokenView child allowance).balanceOf route.reporter ≤ (tokenView child allowance).totalSupply := by
    change _ ≤ child.token.circulating
    rw [valid.1]
    exact pairBound child.token.balances commit.distinct
  have fits : (tokenView child allowance).totalSupply ≤ maxWord := by
    have hc := valid.2.1
    have ht := valid.2.2
    change child.token.circulating ≤ maxWord
    unfold maxWord Inv39.Current.wordLimit at *
    omega
  obtain ⟨stable, supply, debit, credit, spent⟩ :=
    pull_effect commit.distinct pair fits commit.movedOk
  have stable' : moved.theoretical = child.token.theoretical := stable
  have reread : thresholdAt
      (moved.approve route.reporter factory.address
        (thresholdAt child.token.theoretical thresholdDivisor)).theoretical thresholdDivisor =
      thresholdAt child.token.theoretical thresholdDivisor := by
    change thresholdAt moved.theoretical thresholdDivisor = _
    rw [stable']
  rw [reread]
  have live : ((liveState op (funding route op call) clocks).questions key).deadline = 0 ∨
      (liveState op (funding route op call) clocks).checkpoint key.1
        ((liveState op (funding route op call) clocks).questions key).deadline = none := by
    simpa only [opening, liveState, funding, mature_project] using! commit.live
  have escrow : readBalance s.project key =
      ((s.mature key.1 clocks.liveTick clocks.liveAppend).project.questions key).balance := by
    rw [mature_project, ← freeze_balance s.project key.1 clocks.liveTick clocks.liveAppend key]
    change ((freeze s.project key.1 clocks.liveTick clocks.liveAppend).questions key).deadline = 0 ∨
      (freeze s.project key.1 clocks.liveTick clocks.liveAppend).checkpoint key.1
        ((freeze s.project key.1 clocks.liveTick clocks.liveAppend).questions key).deadline = none at live
    rcases live with h | h
    · simp [readBalance, visible, h]
    · simp [readBalance, visible, h]
  have due : amountDue s key clocks T = T - readBalance s.project key := by
    unfold amountDue
    rw [escrow]
  have covered : T - readBalance s.project key ≤ (tokenView child allowance).balanceOf call.caller := by
    rw [← due]
    exact Nat.le.intro ((Nat.add_comm _ _).trans debit)
  have checked : Checked route op call clocks moved.theoretical :=
    ⟨commit.authenticated, commit.distinct, commit.thresholdDivisorPositive,
      commit.burnDivisorPositive, stable', commit.thresholdPositive, live, commit.escrowPositive,
      by
        rw [← due] at covered
        simpa only [amountDue, mature_project] using! covered⟩
  have result := literal (Committed.commit checked)
  obtain ⟨_, positive, _, _, transfers, _, claims, balance, haircut, frame⟩ := result
  have reporterEq : (s.final key T burnDivisor clocks).project =
      (execute route op call clocks moved.theoretical).reporters :=
    final_project s key T burnDivisor clocks commit.allocated
  let remaining := liveInventory - (T - T / burnDivisor)
  let approved := moved.approve route.reporter factory.address T
  let finalRep := (approved.burn route.reporter T).seal route.reporter factory.address remaining
  have funded : T ≤ moved.erc20.balanceOf route.reporter := commit.burnFunded
  have sealFunded : remaining ≤ moved.erc20.balanceOf route.reporter - T := commit.sealFunded
  have finalPayer : finalRep.erc20.balanceOf call.caller = moved.erc20.balanceOf call.caller := by
    by_cases zero : remaining = 0 <;>
      simp [finalRep, approved, Rep.seal, zero, Rep.burn, Rep.approve, approve, writeBalance, commit.distinct]
  have finalAllowance : finalRep.erc20.allowance call.caller route.reporter =
      moved.erc20.allowance call.caller route.reporter := by
    by_cases zero : remaining = 0 <;>
      simp [finalRep, approved, Rep.seal, zero, Rep.burn, Rep.approve, approve, commit.distinct]
  have custody : finalRep.erc20.balanceOf route.reporter =
      moved.erc20.balanceOf route.reporter - T - remaining := by
    by_cases zero : remaining = 0 <;>
      simp [finalRep, approved, Rep.seal, zero, Rep.burn, Rep.approve, approve, writeBalance]
  refine ⟨?_, ?_, positive, due, transfers, by simp [Rep.approve, approve], stable', rfl, supply,
    ?_, ?_, ?_, ?_, ?_, ?_, ?_, seal_credit T burnDivisor liveInventory commit.sealCovered, ?_⟩
  · rw [commit.registryKey]
    exact Nat.ne_of_gt factory.keyFit.1
  · rw [commit.registryKey, commit.registryRead, installed]
  · change moved.erc20.balanceOf route.reporter =
      (tokenView child allowance).balanceOf route.reporter + (T - readBalance s.project key)
    rw [← due]
    exact credit
  · change finalRep.erc20.balanceOf call.caller + (T - readBalance s.project key) = _
    rw [finalPayer, ← due]
    exact debit
  · change finalRep.erc20.allowance call.caller route.reporter =
      (if allowance call.caller route.reporter < maxWord then
        allowance call.caller route.reporter - (T - readBalance s.project key)
       else allowance call.caller route.reporter)
    rw [finalAllowance, ← due]
    exact spent
  · change finalRep.erc20.balanceOf route.reporter + T + remaining = moved.erc20.balanceOf route.reporter
    rw [custody]
    omega
  · change finalRep.erc20.allowance route.reporter factory.address = (if remaining = 0 then T else remaining)
    by_cases zero : remaining = 0 <;>
      simp [finalRep, approved, Rep.seal, zero, Rep.burn, Rep.approve, approve]
  · change finalRep.theoretical = child.token.theoretical - T - remaining
    by_cases zero : remaining = 0 <;>
      simp [finalRep, approved, Rep.seal, zero, Rep.burn, Rep.approve, stable']
  · change finalRep.erc20.totalSupply = child.token.circulating - T - remaining
    have supply' : moved.erc20.totalSupply = child.token.circulating := supply
    by_cases zero : remaining = 0 <;>
      simp [finalRep, approved, Rep.seal, zero, Rep.burn, Rep.approve, approve, supply']
  · change (s.final key T burnDivisor clocks).project.claims = _ ∧ _
    rw [reporterEq]
    exact ⟨claims, balance, haircut, frame⟩

end Inv49.CanonicalFunding
