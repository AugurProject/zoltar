import OpeningWrites

set_option autoImplicit false
set_option maxHeartbeats 6000000
set_option maxRecDepth 8192

namespace Inv54.OpeningWrites.Example

open Inv51 Inv51.Storage Inv54.BidPrefix Inv18.PublicHistory Inv18.PublicView
open Inv54.QuoteRead (mappingBase stateMemory observed)
open SolidCore.Solidity.Source (State)

private def deadline := Inv20.deadline 1
private def args : QuoteCut.StartArgs := ⟨BitVec.ofNat 256 deadline, 100, 1, 100, 21⟩
private def auction : AuctionBinding := ⟨20, 21, 22, 23, 63⟩
private def openingMemory := replay constructed (startWrites args)
private def opening : Observation :=
  ⟨auction, 20, 21, 20, BitVec.ofNat 256 (deadline - 86400), args, args,
    ⟨startWrites args, []⟩, [], 63, constructed, openingMemory⟩

-- The checked INV-20 opening supplies the funded, final-day controller fixture.
private def authentic (obs : Observation) : Prop :=
  obs = opening ∧ 0 < args.target.toNat ∧ 0 < args.inventory.toNat ∧
  auction.minimumCollateralAttoRepPerLot.toNat ≤ args.inventory.toNat ∧
  ∃ q, Inv20.funded opening.time.toNat 100 args.inventory.toNat requireFresh q

private theorem represented : Represented authentic opening := by
  have checked := ClosingRead.example_opening
  dsimp only at checked
  obtain ⟨_, _, _, _, _, _, target, _, _, inventory, _, _, _, funded, floor, _, backed, _⟩ := checked
  have sale : 0 < args.target.toNat ∧ 0 < args.inventory.toNat ∧
      auction.minimumCollateralAttoRepPerLot.toNat ≤ args.inventory.toNat := by
    exact ⟨target, inventory, by simpa only [floor] using! backed⟩
  exact ⟨⟨rfl, sale.1, sale.2.1, sale.2.2, ⟨_, funded⟩⟩, rfl, rfl, rfl, rfl, rfl,
    by unfold controllerAccepts; decide, rfl, by decide, rfl, rfl⟩

private def key : Word := QuoteCut.fullId 1

private theorem separated : MappingFrame mappingBase key :=
  ⟨by native_decide, by native_decide, by native_decide, by native_decide⟩

private def blank : State := { storage := {}, events := [] }

private def install (state : State) (writes : List Store) : State :=
  writes.foldl (fun s entry => s.storeSlot entry.1.toNat entry.2.toNat) state

private theorem install_projects (state : State) (writes : List Store) :
    stateMemory (install state writes) = replay (stateMemory state) writes := by
  induction writes generalizing state with
  | nil => rfl
  | cons entry tail ih =>
    change stateMemory (install (state.storeSlot entry.1.toNat entry.2.toNat) tail) =
      replay (applyStore (stateMemory state) entry) tail
    rw [ih]
    congr 1
    funext addr
    simp only [stateMemory, State.loadSlot, State.storeSlot,
      SolidCore.Solidity.Source.StorageMap.lookup?, SolidCore.Solidity.Source.StorageMap.insertLoop,
      SolidCore.Solidity.Shared.norm]
    change BitVec.ofNat 256 (match (state.storage.insert (entry.1.toNat % 2^256)
      (entry.2.toNat % 2^256))[addr.toNat % 2^256]? with
      | some value => value
      | none => 0) = _
    rw [Nat.mod_eq_of_lt entry.1.isLt, Nat.mod_eq_of_lt entry.2.isLt,
      Nat.mod_eq_of_lt addr.isLt, Std.HashMap.getElem?_insert]
    by_cases same : addr = entry.1
    · subst addr
      simp [applyStore, replaceField, fieldMask]
    · have diff : entry.1.toNat ≠ addr.toNat := fun eq => same (BitVec.toNat_inj.mp eq.symm)
      rw [applyStore, writeField_elsewhere _ _ _ _ _ same]
      simp only [beq_eq_false_iff_ne.mpr diff, Bool.false_eq_true, ite_false]
      unfold stateMemory State.loadSlot SolidCore.Solidity.Source.StorageMap.lookup?
        SolidCore.Solidity.Shared.norm
      change _ = BitVec.ofNat 256 (match state.storage[addr.toNat % 2^256]? with
        | some value => value
        | none => 0)
      rw [Nat.mod_eq_of_lt addr.isLt]

private def openedState := install blank (startWrites args)
def firstWrites : List Store :=
  [(6, 100), (8, 1), (18, 1),
    (bidCell mappingBase 1 0, 9), (bidCell mappingBase 1 1, 1), (bidCell mappingBase 1 2, 84),
    (nodeCell mappingBase 1 0, BitVec.ofNat 256 (2^192)), (nodeCell mappingBase 1 1, 1)]
def secondWrites : List Store :=
  [(6, 200), (8, 2),
    (bidCell mappingBase 2 0, 11), (bidCell mappingBase 2 1, 1), (bidCell mappingBase 2 2, 63),
    (nodeCell mappingBase 2 0, BitVec.ofNat 256 (2^192)), (nodeCell mappingBase 2 1, 1),
    (nodeCell mappingBase 1 0, BitVec.ofNat 256 (2 + 2 * 2^192)), (nodeCell mappingBase 1 1, 2)]

private def firstState := install openedState firstWrites
def quoteState := install firstState secondWrites
private def firstMemory := stateMemory firstState
private def quoteMemory := stateMemory quoteState

private def firstTree : Tree := .node 1 84 1 .empty .empty
private def quoteTree : Tree := .node 1 84 1 (.node 2 63 1 .empty .empty) .empty
private def firstBook : Inv51.Auction := ⟨1, encode firstTree⟩
private def quoteBook : Inv51.Auction := ⟨2, encode quoteTree⟩
private def firstCut : QuoteCut.Cut := ⟨1, firstMemory, firstBook, []⟩
private def quoteCut : QuoteCut.Cut := ⟨2, quoteMemory, quoteBook, []⟩
private def bidTime := deadline - 1
private def forkTime : ForkTimeReads := fun _ _ _ => 0
private def paid : CommittedRefunds := fun _ _ => False

private def later : QuoteCut.Receipts where
  opened := fun _ _ _ _ => False
  submitted := fun binding index before after caller time lots minimum balance returned =>
    binding = auction ∧ time = bidTime ∧ lots = 1 ∧
      ((index = 0 ∧ before = openingMemory ∧ after = firstMemory ∧
        caller = 9 ∧ minimum = 84 ∧ balance = 100 ∧ returned = QuoteCut.fullId 1) ∨
       (index = 1 ∧ before = firstMemory ∧ after = quoteMemory ∧
        caller = 11 ∧ minimum = 63 ∧ balance = 200 ∧ returned = QuoteCut.fullId 2))
  refunded := fun _ _ _ _ _ _ _ _ => False
  readQuote := fun binding index memory selected =>
    binding = auction ∧ index = 2 ∧ memory = quoteMemory ∧ selected = key

private def ctx := context later authentic opening forkTime paid

theorem opening_at_cap_one :
    QuoteCut.Opening (receipts later authentic) auction mappingBase args openingMemory key ∧
    (readScalars openingMemory).targetLots = 1 ∧ openingMemory (ownerCell mappingBase key) = 0 := by
  refine ⟨represented.opening later separated, rfl, ?_⟩
  exact represented.frame _ separated.selectedBid

private theorem firstSnapshot : Snapshot ctx.terms mappingBase firstMemory firstBook := by
  constructor
  · rw [firstBook, (encoded_metadata _).1]
    simp only [firstTree, Represents]
    native_decide
  · native_decide
  · constructor <;> native_decide
  · native_decide
  · native_decide

private theorem quoteSnapshot : Snapshot ctx.terms mappingBase quoteMemory quoteBook := by
  constructor
  · rw [quoteBook, (encoded_metadata _).1]
    simp only [quoteTree, Represents]
    native_decide
  · native_decide
  · constructor <;> native_decide
  · native_decide
  · native_decide

-- Only the abstract Submission interface quantifies over all other narrow IDs.
-- A trace witness supplies this local non-aliasing for its concrete writes.
def BidFrame (id : Id) (writes : List Store) : Prop :=
  ∀ other : Id, other ≠ id → bidCell mappingBase other 0 ∉ writes.map Prod.fst

private theorem firstMemory_replayed : firstMemory = replay openingMemory firstWrites := by
  unfold firstMemory firstState openedState
  rw [install_projects, install_projects]
  have zero : stateMemory blank = constructed := by
    funext addr
    simp [stateMemory, blank, State.loadSlot, SolidCore.Solidity.Source.StorageMap.lookup?, constructed]
  rw [zero]
  rfl

private theorem quoteMemory_replayed : quoteMemory = replay firstMemory secondWrites :=
  install_projects _ _

open Inv18.PublicHistory in
deriving instance DecidableEq for BidRow, BidWrites

private theorem firstSubmission (frame : BidFrame 1 firstWrites) :
    Submission mappingBase openingMemory firstMemory Inv54.genesis firstBook 9 bidTime 1 84 100 1
      ⟨1, 100, ⟨9, false, false, 1, 84⟩⟩ := by
  have row : readBid mappingBase firstMemory 1 = ⟨9, false, false, 1, 84⟩ := by native_decide
  refine ⟨by native_decide, rfl, by native_decide, by native_decide, row, ?_,
    by decide, by native_decide, ?_, ?_⟩
  · rw [row]
    rfl
  all_goals
    intro other distinct
    have same := replay_frame openingMemory firstWrites _ (frame other distinct)
    rw [← firstMemory_replayed] at same
    simp only [readBid, bidField, ownerField, settledField, same]

private theorem secondSubmission (frame : BidFrame 2 secondWrites) :
    Submission mappingBase firstMemory quoteMemory firstBook quoteBook 11 bidTime 1 63 200 2
      ⟨2, 200, ⟨11, false, false, 1, 63⟩⟩ := by
  have row : readBid mappingBase quoteMemory 2 = ⟨11, false, false, 1, 63⟩ := by native_decide
  refine ⟨by native_decide, rfl, by native_decide, by native_decide, row, ?_,
    by decide, by native_decide, ?_, ?_⟩
  · rw [row]
    rfl
  all_goals
    intro other distinct
    have same := replay_frame firstMemory secondWrites _ (frame other distinct)
    rw [← quoteMemory_replayed] at same
    simp only [readBid, bidField, ownerField, settledField, same]

/-- Concrete model application with cap one and two bids at 84 and 63.
    The second bid displaces the first, which returns an ABI-encoded 100. -/
theorem positive_public_application (firstFrame : BidFrame 1 firstWrites)
    (secondFrame : BidFrame 2 secondWrites) :
    observed 154 quoteState 1 = some (SolidCore.Solidity.Source.ABI.encodeWord 100) := by
  have one : QuoteCut.Segment ctx key (QuoteCut.genesisCut openingMemory) firstCut := by
    refine .submit .refl ⟨rfl, rfl, rfl, Or.inl ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩⟩
      firstSnapshot ⟨rfl, by decide⟩ (firstSubmission firstFrame) ?_
    exact fun distinct => False.elim (distinct rfl)
  have both : QuoteCut.Segment ctx key (QuoteCut.genesisCut openingMemory) quoteCut := by
    refine .submit one ⟨rfl, rfl, rfl, Or.inr ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩⟩
      quoteSnapshot ⟨rfl, by decide⟩ (secondSubmission secondFrame) ?_
    intro _
    native_decide
  obtain ⟨id, amount, _, _, _, same, _, abi, _, _, _, _, _, _⟩ :=
    abi_return_from_open represented later forkTime paid separated
      (state := quoteState) rfl both ⟨rfl, rfl, rfl, rfl⟩ .refl
      (by native_decide) (by native_decide) 131 (by decide)
  have foundId : id = 1 := by
    have := congrArg (fun word : Word => word.truncate 96) same.symm
    simpa [key, QuoteCut.fullId] using this
  subst id
  obtain ⟨_, history, _, _⟩ := (both.origin (represented.opening later separated)).1.history
  have actual := (QuoteWrapper.abi_return_of_represents
    (Inv18.Book.StorageRows.admission_facts history.admissions).1
    quoteSnapshot.tree (readBid mappingBase quoteMemory 1 |>.target 1).entry
    (by
      change _ ∈ quoteBook.root.erase.entries
      rw [quoteBook, (encoded_metadata _).1]
      native_decide) 1 (by native_decide) 131 (by decide)).1
  have refund : Inv54.CommittedHistory.quoteAt mappingBase quoteMemory 1 = some 100 := by native_decide
  change observed 154 quoteState 1 =
    (Inv54.CommittedHistory.quoteAt mappingBase quoteMemory 1).map SolidCore.Solidity.Source.ABI.encodeWord at actual
  rw [refund] at actual
  have amountEq : SolidCore.Solidity.Source.ABI.encodeWord amount =
      SolidCore.Solidity.Source.ABI.encodeWord 100 :=
    Option.some.inj (abi.symm.trans actual)
  exact abi.trans (congrArg some amountEq)

end Inv54.OpeningWrites.Example

#print axioms Inv54.OpeningWrites.Example.positive_public_application
#print axioms Inv54.OpeningWrites.Example.opening_at_cap_one
