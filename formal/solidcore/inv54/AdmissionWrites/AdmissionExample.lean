import AdmissionWrites

set_option autoImplicit false

namespace Inv54.AdmissionWrites.Example

open Inv51 Inv51.Storage Inv51.Insertion Inv18.PublicHistory
open Inv54.QuoteCut
open Inv54.OpeningWrites (constructed startWrites replay ownerCell)

private def args : StartArgs := ⟨100000, 100, 1, 100, 21⟩
private def auction : AuctionBinding := ⟨20, 21, 22, 23, 63⟩
private def initial := replay constructed (startWrites args)
private def funded := writeWord initial depositCell 100
private def registered (base : MappingBase) :=
  publish (start base funded 1 9 84 1) 1

private def observation (base : MappingBase) : Observation where
  binding := auction
  occurrence := 0
  before := initial
  after := registered base
  caller := 9
  lots := 1
  minimum := 84
  pullFrom := 9
  pullTo := 21
  pullAmount := 100
  controllerLot := 100
  engineSender := 20
  engineReceiver := 21
  bidder := 9
  engineLots := 1
  engineMinimum := 84
  time := 99999
  balance := 100
  forkRead := 0
  engineReturn := 1
  publicReturn := 1
  depositWord := 100
  published := registered base
  tail := []

private def receipts (base : MappingBase) : Receipts where
  opened := fun _ _ _ _ => False
  submitted := fun binding index before after caller time lots minimum balance returned =>
    binding = auction ∧ index = 0 ∧ before = initial ∧ after = registered base ∧
    caller = 9 ∧ time = 99999 ∧ lots = 1 ∧ minimum = 84 ∧ balance = 100 ∧ returned = 1
  refunded := fun _ _ _ _ _ _ _ _ => False
  readQuote := fun _ _ _ _ => False

private def context (base : MappingBase) : Context :=
  ⟨receipts base, auction, base, args, fun _ _ _ => 0, fun _ _ => False⟩

private def otherKey : Word := BitVec.ofNat 256 (2^96 + 1)

/-- Concrete operands, physical insertion and returned word, with the storage
    separation assumptions made explicit. Also tests a key with the same low
    96 bits by taking that key as the nonselected observation. -/
theorem first_bid {base : MappingBase}
    (addresses : SeparationAt base otherKey)
    (pre : AuctionRep base initial Inv54.genesis)
    (snap : Snapshot (context base).terms base initial Inv54.genesis) :
    ∃ next, Segment (context base) otherKey (genesisCut initial)
        (afterCut (genesisCut initial) (observation base) next) ∧
      fullOwner base (registered base) 1 = 9 ∧
      readField settledField (registered base (ownerCell base 1)) = 0 ∧
      fullOwner base (registered base) otherKey = fullOwner base initial otherKey := by
  have route : Route (fun obs => obs = observation base) base
      otherKey (observation base) := by
    refine ⟨rfl, ⟨rfl, rfl, rfl, rfl, rfl⟩, ⟨rfl, rfl, rfl, rfl⟩, by change 63 ≤ 84; decide, rfl, ?_, rfl, ?_, rfl, rfl,
      rfl, by simp [observation], by simp [observation], by simp [observation], by simp [observation]⟩
    · refine ⟨⟨1, 100, ⟨9, false, false, 1, 84⟩⟩, ?_⟩
      change submitWrites base initial 9 99999 1 84 100 = _
      have root : Inv54.BidPrefix.rootId initial = 0 := rfl
      simp only [submitWrites, root]
      rfl
    · refine Committed.Admission.success (out := 1) (result := start base funded 1 9 84 1)
        (by change 0 < bidLimit; decide) (by change 0 < 1; decide) (by change 1 < 2^128; decide) ?_
      have root : rootId (start base funded 1 9 84 1) = 0 :=
        (root_start addresses.narrow).trans rfl
      exact root ▸ Committed.InsertWrites.leaf _ _
  have link : AtCut (context base) (genesisCut initial) (observation base) :=
    ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩
  obtain ⟨next, _, _, edge, _, _, _, owner, fresh⟩ :=
    route.extend addresses link .refl .genesis pre snap
  obtain ⟨_, _, _, _, _, _, _, _, _, _, frame⟩ :=
    route.refines (ctx := context base) addresses .genesis pre snap
  exact ⟨next, edge, owner, fresh, frame (by change otherKey ≠ 1; decide)⟩

-- Compute both owner reads using Solidity's full-width mapping key.
#guard
  let base := Inv54.QuoteRead.mappingBase
  let after := registered base
  fullOwner base after 1 == 9 &&
    fullOwner base initial otherKey == 0 &&
    fullOwner base after otherKey == 0

end Inv54.AdmissionWrites.Example

#print axioms Inv54.AdmissionWrites.Example.first_bid
