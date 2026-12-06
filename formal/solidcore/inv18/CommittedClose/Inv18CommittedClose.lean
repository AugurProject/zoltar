import PublicHistory
import Inv54Finalization
import Proof

set_option autoImplicit false

namespace Inv18.CommittedClose

open Inv51 Inv51.Storage Inv54 Inv54.Lifecycle
open Inv18.PublicView (Clearing readScalars previewFinalization expected expected_fill)
open Inv18.OrdinalPrices (selectedMinimum)
open FixedPrefix (PrefixFeasible)
open Inv18.PublicHistory (AuctionBinding Trace ForkTimeReads CommittedRefunds)
open Inv54.ClosingRead (capWord floorWord)
open ClosingRead (Capital FeedConfig Attempt CapitalTrace NativeRead choiceDeadline
  canonical blank quote exposure operands)

/-- The controller's post-open fields and the engine start fields describe the
    same auction. The engine stores the inventory passed by the controller. -/
structure OpenedTerms (terms : Terms) (auction : AuctionBinding)
    (parent : Nat) (adapter : ClosingRead.Auction) : Prop where
  engineController : terms.authority = auction.controller.toNat
  deadline : terms.deadline = Inv20.deadline parent
  target : terms.cap = adapter.lots
  lotSize : terms.lotValue = adapter.lot
  inventory : terms.inventory = adapter.inventory
  grid : terms.grid = adapter.grid
  lotPositive : 0 < terms.lotValue
  targetBound : terms.cap ≤ (2^128 - 1) / terms.lotValue

/-- The two ABI words and the block timestamp of the observed engine call. -/
structure EngineCall where
  cap : Word
  floor : Word
  timestamp : Nat

abbrev BlockTimes := Nat → Nat

abbrev CommittedFinalizations :=
  AuctionBinding → Nat → EngineCall → Memory → Memory → Clearing → Prop

/-- Check the raw ABI operands against the committed engine model's encoding.
    The engine run consumes the observed floor and timestamp. -/
def runObserved (base : MappingBase) (before : Memory) (sender controller : Nat)
    (flag : Bool) (call : EngineCall) : Option (Clearing × Memory) :=
  if call.cap = capWord before flag ∧ call.floor = floorWord flag call.floor then
    Inv54.Finalization.run base before sender controller call.timestamp flag call.floor
  else none

noncomputable def eligibleFlag (parent fork : Nat) (adapter : ClosingRead.Auction)
    (capital : Capital) (q : Inv20.Quote) : Bool := by
  classical
  exact decide (Inv20.eligible (Inv20.deadline parent) fork (exposure adapter capital) adapter.inventory q)

noncomputable def quoteFloor (parent fork : Nat) (adapter : ClosingRead.Auction)
    (capital : Capital) (q : Inv20.Quote) : Word :=
  BitVec.ofNat 256 (operands parent fork adapter capital q).2

theorem invocation_operands {terms : Terms} {auction : AuctionBinding} {parent fork : Nat}
    {adapter : ClosingRead.Auction} {before : Memory} {capital : Capital} {q : Inv20.Quote}
    (opened : OpenedTerms terms auction parent adapter)
    (matched : Inv18.Eligible.MatchesTerms terms before)
    (fits : (operands parent fork adapter capital q).2 < 2^256) :
    let flag := eligibleFlag parent fork adapter capital q
    let floor := quoteFloor parent fork adapter capital q
    ((capWord before flag).toNat, (floorWord flag floor).toNat) =
      operands parent fork adapter capital q := by
  classical
  dsimp only [eligibleFlag, quoteFloor, capWord, floorWord]
  by_cases eligible : Inv20.eligible (Inv20.deadline parent) fork
      (exposure adapter capital) adapter.inventory q
  · rw [ClosingRead.eligible_operands _ _ _ _ _ eligible] at fits ⊢
    simp [eligible, matched.cap, opened.target, BitVec.toNat_ofNat, Nat.mod_eq_of_lt fits]
  · simp [eligible, operands, Inv20.engineRequest]

private theorem fresh_preview_guards {base : MappingBase} {before : Memory}
    {cap floor : Word} {result : Clearing}
    (fresh : (readScalars before).finalized = false)
    (success : previewFinalization base before cap floor 138 = some result) :
    (readScalars before).closesAt.toNat ≠ 0 ∧
    cap.toNat ≤ (readScalars before).targetLots.toNat ∧
    (readScalars before).repGrid.toNat ≠ 0 ∧
    floor.toNat % (readScalars before).repGrid.toNat = 0 := by
  unfold previewFinalization Inv18.PublicView.run at success
  rw [ite_eq_right (by simp [fresh])] at success
  split at success
  · cases success
  · rename_i guard
    simp only [not_or, Nat.not_lt] at guard
    exact ⟨guard.1, guard.2.1, guard.2.2.1, Classical.byContradiction guard.2.2.2⟩

/-- The public history ends at the committed call's pre-write snapshot.
    The oracle and capital operands refer to the fixed deadline, while the
    book includes all successful early refunds up to the finalization call. -/
theorem accounting {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds}
    {committed : CommittedFinalizations} {blockTime : BlockTimes}
    {occurrence parent fork : Nat} {call : EngineCall}
    {before after : Memory} {book : Inv51.Auction} {events : List Entry}
    {adapter : ClosingRead.Auction} {cfg : FeedConfig}
    {atClose atFinalize : Capital} {pre post : List Attempt} {result : Clearing}
    (trace : Trace terms auction base forkTime paid occurrence before book events)
    (opened : OpenedTerms terms auction parent adapter)
    (apart : Inv54.Finalization.MappingApart base)
    (deployed : 0 < parent)
    (closeHistory : CapitalTrace (choiceDeadline parent) 0 ⟨0, 0, 0⟩ atClose)
    (finalHistory : CapitalTrace (choiceDeadline parent) (Inv20.deadline parent) atClose atFinalize)
    (native : NativeRead parent fork)
    (sameForkRead : fork = (forkTime occurrence auction.zoltar auction.universeId).toNat)
    (late : ∀ attempt ∈ post, Inv20.deadline parent ≤ attempt.now)
    (floorFits : (operands parent fork adapter atFinalize
      (quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank))).2 < 2^256)
    (timestampRead : call.timestamp = blockTime occurrence)
    (calldataRead :
      let q := quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank)
      (call.cap.toNat, call.floor.toNat) = operands parent fork adapter atFinalize q)
    (success :
      let q := quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank)
      runObserved base before auction.controller.toNat terms.authority
        (eligibleFlag parent fork adapter atFinalize q) call = some (result, after))
    (commit : committed auction occurrence call before after result) :
    let close := operands parent 0 adapter atClose
      (quote cfg (canonical (Inv20.deadline parent) cfg pre blank))
    let entries := book.root.erase.entries.filter (fun bid => !(events.map Prod.fst).contains bid.1)
    let feasible := PrefixFeasible (demand entries) close.1 terms.inventory close.2
      (selectedMinimum entries)
    committed auction occurrence call before after result ∧
    call.timestamp = blockTime occurrence ∧
    (call.cap.toNat, call.floor.toNat) = close ∧
    (∃ records : List Inv18.PublicHistory.RefundPayout,
      records.map (fun record => record.id.toNat) = events.map Prod.fst ∧
      (∀ record ∈ records, paid auction record ∧ record.occurrence < occurrence) ∧
      records.Pairwise (fun newer older => older.occurrence < newer.occurrence)) ∧
    (readScalars after).finalized = true ∧ (readScalars after).clearing = result ∧
    (∀ cap floor fuel, previewFinalization base after cap floor fuel = some result) ∧
    feasible result.filledLots ∧ (∀ j, feasible j → j ≤ result.filledLots) ∧
    result = expected close.1 close.2 terms.lotValue result.filledLots
      (selectedMinimum book.root.erase.entries result.filledLots) := by
  subst fork
  let fork := (forkTime occurrence auction.zoltar auction.universeId).toNat
  obtain ⟨snapshot, history, _, _⟩ := trace.history
  let q := quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank)
  let flag := eligibleFlag parent fork adapter atFinalize q
  let floor := quoteFloor parent fork adapter atFinalize q
  have actual := invocation_operands opened snapshot.termsMatch floorFits
  change ((capWord before flag).toNat, (floorWord flag floor).toNat) = _ at actual
  have encoded := calldataRead.trans actual.symm
  have capRead : call.cap = capWord before flag :=
    BitVec.toNat_inj.mp (congrArg Prod.fst encoded)
  have floorRead : call.floor = floorWord flag floor :=
    BitVec.toNat_inj.mp (congrArg Prod.snd encoded)
  have floorNormalized : call.floor = floorWord flag call.floor := by
    rw [floorRead]
    cases flag <;> rfl
  change runObserved base before auction.controller.toNat terms.authority flag call =
    some (result, after) at success
  rw [runObserved, ite_eq_left ⟨capRead, floorNormalized⟩] at success
  obtain ⟨preview, finalized, clearing, readback, _, _⟩ :=
    Inv54.Finalization.successful_readback apart success
  change previewFinalization base before (capWord before flag) (floorWord flag call.floor) 138 =
    some result at preview
  rw [← capRead, ← floorNormalized] at preview
  have frozen := ClosingRead.close_operands parent fork adapter cfg atClose atFinalize pre post
    deployed closeHistory finalHistory native late
  have pair := calldataRead.trans frozen
  have capEq := congrArg Prod.fst pair
  have floorEq := congrArg Prod.snd pair
  dsimp only at capEq floorEq
  obtain ⟨started, within, grid, aligned⟩ := fresh_preview_guards snapshot.fresh preview
  have cashFits : terms.cap * terms.lotValue < 2^256 :=
    Nat.lt_of_le_of_lt ((Nat.le_div_iff_mul_le opened.lotPositive).mp opened.targetBound) (by decide)
  have height := (Inv51.catalogue (Inv18.Book.StorageRows.admission_facts history.admissions).1).2.2
  obtain ⟨_, feasible, greatest⟩ := Inv18.Eligible.represented_final terms history snapshot.tree
    opened.lotPositive call.cap.toNat call.floor.toNat
    (snapshot.termsMatch.cap ▸ within)
  have full := (Inv18.PublicView.represented_preview history.admissions snapshot.tree
    call.cap call.floor 138 snapshot.fresh started within grid aligned
    (by rw [snapshot.termsMatch.cap, snapshot.termsMatch.lotValue]; exact cashFits)
    (by omega)).1
  rw [snapshot.termsMatch.inventory, snapshot.termsMatch.lotValue] at full
  have fields := Option.some.inj (preview.symm.trans full)
  have fill := congrArg Clearing.filledLots fields
  simp only [expected_fill] at fill
  rw [← fill, capEq, floorEq] at feasible greatest
  rw [← fill, capEq, floorEq] at fields
  exact ⟨commit, timestampRead, pair, trace.refund_log_complete, finalized, clearing, readback, feasible, greatest, fields⟩

end Inv18.CommittedClose

#print axioms Inv18.CommittedClose.invocation_operands
#print axioms Inv18.CommittedClose.accounting
