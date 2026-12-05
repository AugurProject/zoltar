import PublicHistory
import Inv54Finalization
import Inv20

set_option autoImplicit false
set_option maxRecDepth 4096

/-! Storage and receipts for two admitted bids and one refund. -/
namespace TwoBidAuction

open Inv51.Storage

def deadline := Inv20.deadline 1
def delayed := Inv20.earliest 1

def base : MappingBase := fun key slot =>
  BitVec.ofNat 256 (100 + 8 * key.toNat + if slot.toNat = nodesSlot then 4 else 0)

open Inv51 Inv54 Inv54.Lifecycle Inv18.PublicHistory
open Inv18.Eligible (MatchesTerms)
open Inv54.Finalization (MappingApart changedCells)

def terms : Inv54.Lifecycle.Terms := ⟨deadline, 100, 1, 100, 21, 20⟩
def forkTime : ForkTimeReads := fun occurrence _ _ =>
  if occurrence = 3 then BitVec.ofNat 256 delayed else 0
def blockTime : Nat → Nat := fun occurrence =>
  match occurrence with
  | 0 => deadline - 2
  | 1 => deadline - 1
  | 2 => deadline + 1
  | _ => delayed + 1

def memory (phase : Nat) : Memory := fun address =>
  BitVec.ofNat 256 (match address.toNat with
    | 0 => deadline
    | 1 | 3 => 100
    | 2 => 1
    | 4 => 84
    | 5 => 21
    | 6 => 100 * min phase 2
    | 7 => if phase ≥ 3 then 100 else 0
    | 8 => min phase 2
    | 18 => if phase = 0 then 0 else 1
    | 108 => if phase = 0 then 0 else 9 + (if phase ≥ 3 then 2^160 else 0)
    | 109 => if phase ≥ 1 then 1 else 0
    | 110 => if phase ≥ 1 then 84 else 0
    | 112 => if phase ≥ 2 then 2 else 0
    | 113 => min phase 2
    | 116 => if phase ≥ 2 then 11 else 0
    | 117 => if phase ≥ 2 then 1 else 0
    | 118 => if phase ≥ 2 then 42 else 0
    | 121 => if phase ≥ 2 then 1 else 0
    | _ => 0)

def firstTree : Tree := .node 1 84 1 .empty .empty
def finalTree : Tree := .node 1 84 1 (.node 2 42 1 .empty .empty) .empty
def first : Inv51.Auction := ⟨1, encode firstTree⟩
def book : Inv51.Auction := ⟨2, encode finalTree⟩
def payout : RefundPayout := ⟨2, 1, 10, 100⟩
def paidFor (auction : AuctionBinding) : CommittedRefunds := fun binding record =>
  binding = auction ∧ record = payout ∧ blockTime record.occurrence > deadline

theorem matching (phase : Nat) : MatchesTerms terms (memory phase) :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

theorem cellAddress (id : Id) (slot : Nat) (small : slot < 3) :
    (bidCell base id slot).toNat = 100 + 8 * id.toNat + slot ∧
    (nodeCell base id slot).toNat = 100 + 8 * id.toNat + 4 + slot := by
  have bound := id.isLt
  have extendFits : id.toNat < 2^256 := by omega
  have fits : 100 + 8 * id.toNat + 4 + slot < 2^256 := by omega
  simp [bidCell, nodeCell, base, bidsSlot, nodesSlot, BitVec.toNat_add,
    BitVec.toNat_ofNat, Nat.mod_eq_of_lt extendFits,
    Nat.mod_eq_of_lt (by omega : 100 + 8 * id.toNat < 2^256),
    Nat.mod_eq_of_lt (by omega : 100 + 8 * id.toNat + slot < 2^256),
    Nat.mod_eq_of_lt (by omega : 100 + 8 * id.toNat + 4 < 2^256),
    Nat.mod_eq_of_lt (by omega : slot < 2^256), Nat.mod_eq_of_lt fits]

theorem apart : MappingApart base := by
  constructor <;> intro id slot small cell
  · have address := (cellAddress id slot small).2
    simp [changedCells, ← BitVec.toNat_inj] at cell
    omega
  · have address := (cellAddress id slot small).1
    simp [changedCells, ← BitVec.toNat_inj] at cell
    omega

theorem submissionFrame (phase : Nat) (id : Id)
    (step : (phase = 0 ∧ id = 1) ∨ (phase = 1 ∧ id = 2)) :
    ∀ other, other ≠ id → memory (phase + 1) (bidCell base other 0) = memory phase (bidCell base other 0) := by
  intro other distinct
  have key : other.toNat ≠ id.toNat := fun same => distinct (BitVec.toNat_inj.mp same)
  have address := (cellAddress other 0 (by decide)).1
  rcases step with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;>
    (first | change other.toNat ≠ 1 at key | change other.toNat ≠ 2 at key) <;>
    simp only [memory] <;> split <;> first | rfl | omega

theorem firstSubmission :
    Submission base (memory 0) (memory 1) genesis first 9 (blockTime 0) 1 84 100 1
      ⟨1, 100, ⟨9, false, false, 1, 84⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrame 0 1 (Or.inl ⟨rfl, rfl⟩) other distinct]

theorem secondSubmission :
    Submission base (memory 1) (memory 2) first book 11 (blockTime 1) 1 42 200 2
      ⟨2, 200, ⟨11, false, false, 1, 42⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrame 1 2 (Or.inr ⟨rfl, rfl⟩) other distinct]

theorem refundPayment (auction : AuctionBinding) :
    Payment auction base (paidFor auction) 2 (memory 2) (memory 3) 1 9 10 ⟨100, 100⟩ := by
  refine ⟨rfl, rfl, rfl, ⟨rfl, rfl, by decide⟩, rfl, ?_, ?_⟩
  · intro other
    have address := (cellAddress other 0 (by decide)).1
    simp only [readBid, bidField, ownerField, memory]
    split <;> first | rfl | omega
  · intro other distinct
    have key : other.toNat ≠ 1 := fun same => distinct (BitVec.toNat_inj.mp same)
    have address := (cellAddress other 0 (by decide)).1
    simp only [readBid, bidField, settledField, memory]
    split <;> first | rfl | omega

end TwoBidAuction
