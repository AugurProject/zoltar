import Inv54CurrentReads

set_option autoImplicit false
set_option maxRecDepth 4096

namespace Inv54.Current.Examples

open Inv51 Inv51.Storage Inv54
open Inv18.PublicView (Bound previewFinalization)

-- Clone words 3 (closing time) and 4 (inventory of 12 REP units).
private def bound : Bound := ⟨10, 12⟩

-- Each mapping row gets its own address range.
private def base : MappingBase := fun key slot =>
  BitVec.ofNat 256 (100 + 8 * key.toNat + if slot.toNat = nodesSlot then 4 else 0)

/-- An opened auction with lots of 3 units, a target of 6 lots and a REP grid of 2.
    Bid 1 (owner 9) asks 4 per lot for 5 lots and bid 2 (owner 11) asks 4 for 2 lots,
    so bid 2 ranks after all five lots of bid 1. The root is bid 1 with bid 2 on its
    right. -/
private def memory (settled : Bool) : Memory := fun address =>
  BitVec.ofNat 256 (match address.toNat with
    | 1 => 2^160
    | 2 => 3
    | 3 => 6
    | 4 => 2
    | 20 => 1
    | 108 => 9
    | 109 => 5
    | 110 => 4
    | 112 => 2 * 2^96
    | 113 => 7
    | 116 => 11 + if settled then 2^160 else 0
    | 117 => 2
    | 118 => 4
    | 121 => 2
    | _ => 0)

/-- At the original target and floor zero the inventory funds min(6, 12 / 4) = 3 lots,
    all from bid 1. Bid 2 is excluded: its early refund returns both lots of 3 units,
    and its fill at that close is zero. Bid 1 may still win and cannot refund early. -/
theorem excluded_bid_refunds :
    quoteAt base bound (memory false) 2 = some 6 ∧
      quoteAt base bound (memory false) 1 = some 0 ∧
      previewFinalization base bound (memory false) 6 0 138 = some ⟨4, 3, 9, 12, false⟩ ∧
      fillAt base (memory false) 2 3 = some 0 ∧
      fillAt base (memory false) 1 3 = some 3 :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

/-- A smaller raise limit or a higher grid floor cannot restore bid 2. -/
theorem restricted_closes_exclude :
    previewFinalization base bound (memory false) 2 0 138 = some ⟨4, 2, 6, 8, true⟩ ∧
      fillAt base (memory false) 2 2 = some 0 ∧
      previewFinalization base bound (memory false) 6 6 138 = some ⟨6, 2, 6, 12, false⟩ ∧
      fillAt base (memory false) 2 2 = some 0 :=
  ⟨rfl, rfl, rfl, rfl⟩

/-- After the refund sets the settled flag, the quote is zero and the bid stays in the
    book: bid 1's fill at the original close is unchanged. -/
theorem refunded_bid_quotes_zero :
    quoteAt base bound (memory true) 2 = some 0 ∧
      previewFinalization base bound (memory true) 6 0 138 = some ⟨4, 3, 9, 12, false⟩ ∧
      fillAt base (memory true) 1 3 = some 3 :=
  ⟨rfl, rfl, rfl⟩

end Inv54.Current.Examples

#print axioms Inv54.Current.Examples.excluded_bid_refunds
#print axioms Inv54.Current.Examples.restricted_closes_exclude
#print axioms Inv54.Current.Examples.refunded_bid_quotes_zero
