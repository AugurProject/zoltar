import RecoveryBoundary

namespace Inv12.FullAllocation

set_option autoImplicit false

open Inv11.GrossShare (Source OwnerChoice)
open Inv12.Choices (Child)
open Inv12.RecoveryBoundary (Boundary beforeFunding cash choices exported frozen initialNeutral)

-- An ordinary position contributes one piece. A live auction adapter leaf
-- contributes one piece per still-unmaterialized positive winning allocation.
structure Liability where
  owner : Nat
  commitment : Nat
  bid : Option Nat := none

def weight (pieces : List Liability) : Nat := (pieces.map Liability.commitment).sum

inductive Root where
  | empty
  | position (pieces : List Liability)
  | branch (left right : Root)

def Root.commitment : Root → Nat
  | .empty => 0
  | .position pieces => weight pieces
  | .branch left right => left.commitment + right.commitment

def Root.inventory : Root → List Liability
  | .empty => []
  | .position pieces => pieces
  | .branch left right => left.inventory ++ right.inventory

theorem root_inventory_weight (root : Root) : weight root.inventory = root.commitment := by
  induction root with
  | empty | position => rfl
  | branch left right hl hr =>
    simp [Root.inventory, Root.commitment, weight, List.sum_append_nat, ← hl, ← hr]

structure Inventory where
  active : Root
  current : Root
  next : Root

def Inventory.pieces (inventory : Inventory) : List Liability :=
  inventory.active.inventory ++ inventory.current.inventory ++ inventory.next.inventory

structure AtFreeze (source : Source) (inventory : Inventory) : Prop where
  active : source.observation.activeCommitment = inventory.active.commitment
  current : source.observation.currentCommitment = inventory.current.commitment
  next : source.observation.nextCommitment = inventory.next.commitment

theorem denominator {source : Source} {inventory : Inventory} (atFreeze : AtFreeze source inventory) :
    frozen source = weight inventory.pieces := by
  rw [frozen, (Inv11.GrossShare.frozen_operands source.observation).2,
    atFreeze.active, atFreeze.current, atFreeze.next]
  simp [Inventory.pieces, weight, List.sum_append_nat, ← root_inventory_weight, Nat.add_assoc]

private theorem weight_perm {left right : List Liability} (perm : left.Perm right) :
    weight left = weight right := by
  induction perm with
  | nil => rfl
  | cons _ _ ih =>
    simp [weight] at ih ⊢
    rw [ih]
  | swap =>
    simp [weight]
    omega
  | trans _ _ left right => exact left.trans right

def owned (owner : Nat) (pieces : List Liability) : List Liability :=
  pieces.filter fun piece => piece.owner == owner

def unchosen (owner : Nat) (pieces : List Liability) : List Liability :=
  pieces.filter fun piece => piece.owner != owner

inductive Position where
  | missing
  | retired
  | live (rep : Nat) (pieces : List Liability)

structure Read where
  exported : Bool
  pending : Nat
  adapter : Bool
  position : Position

-- Project the fields read by choose. Missing and retired positions yield
-- the zero payload after settlement, which choose cannot commit.
def payload (read : Read) : Option (Nat × Nat) :=
  if read.exported || read.pending != 0 || read.adapter then none
  else
    match read.position with
    | .missing | .retired => some (0, 0)
    | .live rep pieces => some (rep, weight pieces)

def Materialized (claimed : Nat → Prop) (piece : Liability) : Prop :=
  match piece.bid with
  | none => True
  | some bid => claimed bid

-- Source correspondence for one committed read. The live owner position's
-- pieces may arrive in any order. 'claimed' is sampled at that read.
structure Export (remaining : List Liability) (record : OwnerChoice) where
  read : Read
  claimed : Nat → Prop
  backed : match read.position with
    | .missing | .retired => True
    | .live _ pieces => pieces.Perm (owned record.owner remaining) ∧
        ∀ piece ∈ pieces, Materialized claimed piece
  returned : payload read = some (record.rep, record.commitment)
  principal : 0 < record.rep
  liability : 0 < record.commitment

theorem export_commitment {remaining : List Liability} {record : OwnerChoice}
    (entry : Export remaining record) : record.commitment = weight (owned record.owner remaining) := by
  rcases entry with ⟨⟨used, pending, adapter, position⟩, claimed, backed, returned, principal, liability⟩
  by_cases blocked : (used || pending != 0 || adapter) = true
  · simp [payload, blocked] at returned
  · cases position with
    | missing | retired =>
      simp [payload, blocked] at returned
      omega
    | live rep pieces =>
      simp [payload, blocked] at returned
      exact returned.2.symm.trans (weight_perm backed.1)

private theorem partition_weight (owner : Nat) (pieces : List Liability) :
    weight pieces = weight (owned owner pieces) + weight (unchosen owner pieces) := by
  induction pieces with
  | nil => rfl
  | cons piece rest ih =>
    by_cases h : piece.owner = owner <;>
      simp [owned, unchosen, weight, h] at ih ⊢ <;> omega

theorem export_removes_once {remaining : List Liability} {record : OwnerChoice}
    (entry : Export remaining record) :
    weight remaining = record.commitment + weight (unchosen record.owner remaining) ∧
      owned record.owner (unchosen record.owner remaining) = [] := by
  refine ⟨by rw [export_commitment entry, ← partition_weight], ?_⟩
  apply List.eq_nil_iff_forall_not_mem.mpr
  simp [owned, unchosen, List.mem_filter]

-- Residual accounting leaves the actual parent index intact. A read may
-- follow any number of claims that preserve the liability pieces.
inductive Run : List Liability → List OwnerChoice → List Liability → Prop where
  | done (pieces : List Liability) : Run pieces [] pieces
  | choose {pieces remainder : List Liability} {record : OwnerChoice} {rest : List OwnerChoice}
      (entry : Export pieces record) (tail : Run (unchosen record.owner pieces) rest remainder) :
      Run pieces (record :: rest) remainder

theorem conservation {pieces remainder : List Liability} {records : List OwnerChoice}
    (run : Run pieces records remainder) : weight pieces = exported records + weight remainder := by
  induction run with
  | done => simp [exported]
  | choose entry _ ih =>
    rw [(export_removes_once entry).1, ih]
    simp [exported, Nat.add_assoc]

theorem residual_membership {pieces remainder : List Liability} {records : List OwnerChoice}
    (run : Run pieces records remainder) (piece : Liability) :
    piece ∈ remainder ↔ piece ∈ pieces ∧ piece.owner ∉ records.map OwnerChoice.owner := by
  induction run with
  | done => simp
  | choose entry _ ih =>
    rw [ih]
    simp only [unchosen, List.mem_filter, bne_iff_ne, List.map_cons, List.mem_cons]
    simp [not_or, and_assoc]

private theorem recorded_owner_has_piece {pieces remainder : List Liability}
    {records : List OwnerChoice} (run : Run pieces records remainder) (owner : Nat)
    (recorded : owner ∈ records.map OwnerChoice.owner) :
    ∃ piece ∈ pieces, piece.owner = owner := by
  induction run with
  | done => simp at recorded
  | @choose pending _ record _ entry _ ih =>
    simp only [List.map_cons, List.mem_cons] at recorded
    rcases recorded with rfl | later
    · have positive := entry.liability
      rw [export_commitment entry] at positive
      cases h : owned record.owner pending with
      | nil => simp [h, weight] at positive
      | cons piece rest =>
        have member : piece ∈ owned record.owner pending := by simp [h]
        exact ⟨piece, (List.mem_filter.mp member).1, by simpa [owned] using (List.mem_filter.mp member).2⟩
    · obtain ⟨piece, member, same⟩ := ih later
      exact ⟨piece, (List.mem_filter.mp member).1, same⟩

theorem unique_exports {pieces remainder : List Liability} {records : List OwnerChoice}
    (run : Run pieces records remainder) : (records.map OwnerChoice.owner).Nodup := by
  induction run with
  | done => simp
  | choose entry tail ih =>
    refine List.nodup_cons.mpr ⟨?_, ih⟩
    intro repeated
    obtain ⟨piece, member, same⟩ := recorded_owner_has_piece tail _ repeated
    have different := (List.mem_filter.mp member).2
    simp [same] at different

-- Full selection is owner coverage of the frozen liability pieces.
def Covers (pieces : List Liability) (records : List OwnerChoice) : Prop :=
  ∀ piece ∈ pieces, piece.owner ∈ records.map OwnerChoice.owner

theorem full_export_sum {source : Source} {inventory : Inventory}
    {records : List OwnerChoice} {remainder : List Liability}
    (atFreeze : AtFreeze source inventory) (run : Run inventory.pieces records remainder)
    (full : Covers inventory.pieces records) : exported records = frozen source := by
  have empty : remainder = [] := by
    apply List.eq_nil_iff_forall_not_mem.mpr
    intro piece member
    obtain ⟨original, absent⟩ := (residual_membership run piece).mp member
    exact absent (full piece original)
  rw [denominator atFreeze, conservation run, empty]
  simp [weight]

theorem full_recovery {source : Source} {inScope : Child → Prop} {inventory : Inventory}
    {remainder : List Liability} (boundary : Boundary source inScope)
    (atFreeze : AtFreeze source inventory)
    (run : Run inventory.pieces (choices boundary.journal) remainder)
    (full : Covers inventory.pieces (choices boundary.journal))
    (nonempty : 0 < (beforeFunding boundary).children.length) :
    (beforeFunding boundary).assigned ≤ cash source ∧
      initialNeutral boundary ≤ (beforeFunding boundary).children.length - 1 :=
  RecoveryBoundary.fully_chosen boundary (full_export_sum atFreeze run full) nonempty

private def lot : Liability := ⟨1, 2, some 7⟩
private def current : Liability := ⟨1, 1, none⟩
private def nextOne : Liability := ⟨2, 1, none⟩
private def nextTwo : Liability := ⟨3, 2, none⟩

private def fixture : Inventory :=
  ⟨.position [lot], .position [current], .branch (.position [nextOne]) (.position [nextTwo])⟩

private def sourceFixture : Source := ⟨⟨5, 2, 1, 3⟩, fun outcome => outcome % 2⟩
private def first : OwnerChoice := ⟨2, 1, 4, 1⟩
private def second : OwnerChoice := ⟨1, 0, 7, 3⟩
private def last : OwnerChoice := ⟨3, 2, 5, 2⟩

private def firstExport : Export fixture.pieces first where
  read := ⟨false, 0, false, .live 4 [nextOne]⟩
  claimed := fun _ => False
  backed := ⟨.refl _, by intro piece member; obtain rfl := List.mem_singleton.mp member; trivial⟩
  returned := rfl
  principal := by decide
  liability := by decide

private def secondExport : Export (unchosen first.owner fixture.pieces) second where
  read := ⟨false, 0, false, .live 7 [current, lot]⟩
  claimed := (· = 7)
  backed := by
    refine ⟨.swap _ _ [], ?_⟩
    intro piece member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl <;> simp [Materialized, current, lot]
  returned := rfl
  principal := by decide
  liability := by decide

private def lastExport : Export
    (unchosen second.owner (unchosen first.owner fixture.pieces)) last where
  read := ⟨false, 0, false, .live 5 [nextTwo]⟩
  claimed := (· = 7)
  backed := ⟨.refl _, by intro piece member; obtain rfl := List.mem_singleton.mp member; trivial⟩
  returned := rfl
  principal := by decide
  liability := by decide

set_option maxRecDepth 1024 in
private def boundaryFixture : Boundary sourceFixture (· < 2) where
  forkTime := 1
  forkExists := by decide
  timestamp := SourceGuard.deadline 1
  recoveryGuard := Nat.le_refl _
  initial := Choices.initial
  clean := ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl, rfl⟩⟩
  journal := [⟨2, .choose first⟩, ⟨3, .foreignChoice 9 10 5 3⟩,
    ⟨4, .choose second⟩, ⟨5, .choose last⟩]
  valid := by
    intro entry member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl | rfl | rfl <;>
      simp [RecoveryBoundary.Valid, SourceGuard.choose, SourceGuard.deadline, sourceFixture,
        first, second, last]
  uniqueOwners := by decide
  positiveExports := by
    intro choice member
    change choice ∈ [first, second, last] at member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl | rfl <;> decide
  positiveFrozen := fun _ => by decide

theorem full_example :
    initialNeutral boundaryFixture ≤ (beforeFunding boundaryFixture).children.length - 1 ∧
      (beforeFunding boundaryFixture).children.length = 2 ∧
      (beforeFunding boundaryFixture).gross 1 = 0 ∧ initialNeutral boundaryFixture = 1 := by
  have run : Run fixture.pieces (choices boundaryFixture.journal) [] :=
    .choose firstExport (.choose secondExport (.choose lastExport (.done [])))
  refine ⟨(full_recovery boundaryFixture ⟨rfl, rfl, rfl⟩ run ?_ (by decide)).2, by decide⟩
  intro piece member
  change piece ∈ [lot, current, nextOne, nextTwo] at member
  simp only [List.mem_cons, List.not_mem_nil, or_false] at member
  rcases member with rfl | rfl | rfl | rfl <;> decide

theorem pending_example :
    payload ⟨false, 1, false, .live 3 [current]⟩ = none ∧
      payload ⟨false, 0, true, .live 4 [lot]⟩ = none ∧
      6 = exported [first] + weight (unchosen first.owner fixture.pieces) ∧
      lot ∈ unchosen first.owner fixture.pieces := by
  exact ⟨rfl, rfl, conservation (.choose firstExport (.done _)), List.Mem.head _⟩

theorem empty_position_example :
    payload ⟨false, 0, false, .missing⟩ = some (0, 0) ∧
      payload ⟨false, 0, false, .retired⟩ = some (0, 0) ∧
      payload ⟨true, 0, false, .live 4 [nextOne]⟩ = none := by decide

#print axioms root_inventory_weight
#print axioms denominator
#print axioms export_commitment
#print axioms export_removes_once
#print axioms conservation
#print axioms residual_membership
#print axioms unique_exports
#print axioms full_export_sum
#print axioms full_recovery
#print axioms full_example
#print axioms pending_example
#print axioms empty_position_example

end Inv12.FullAllocation
