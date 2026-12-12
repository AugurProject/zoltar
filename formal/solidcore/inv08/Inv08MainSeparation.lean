import Inv08MainPairRepresentation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

def lastOf (p : Current.Pair) (kind : Nat) := if kind=0 then p.purchase.last else p.resolution.last
def address (kind id field : Nat) := memberSlot (recordSlot (MainFunding.base kind) id) field

/-- Separation only for the two finite funded prefixes and the nine scalar slots. -/
structure Separated (p : Current.Pair) : Prop where
  scalar : ∀ kind,kind<2 → ∀ id,id≤lastOf p kind → ∀ field,field<3 → ∀ slot,slot<9 →
    Shared.norm (address kind id field)≠Shared.norm slot
  records : ∀ kind,kind<2 → ∀ id,id≤lastOf p kind → ∀ field,field<3 →
    ∀ otherKind,otherKind<2 → ∀ otherId,otherId≤lastOf p otherKind → ∀ otherField,otherField<3 →
      (kind≠otherKind ∨ id≠otherId ∨ field≠otherField) →
      Shared.norm (address kind id field)≠Shared.norm (address otherKind otherId otherField)

theorem Separated.purchaseApart (sep : Separated p) (h : PairRep state p) :
    MainPublicRelease.PurchaseRecordsApart state := by
  intro id bound offset small changed changeBound
  rw [h.purchase.latest] at bound
  have cases : changed=0 ∨ changed=1 ∨ changed=2 := by omega
  rcases cases with rfl|rfl|rfl
  · exact sep.scalar 0 (by decide) id bound offset small 5 (by decide)
  · exact sep.scalar 0 (by decide) id bound offset small 6 (by decide)
  · exact sep.scalar 0 (by decide) id bound offset small 7 (by decide)

end Inv08.MainHistory
