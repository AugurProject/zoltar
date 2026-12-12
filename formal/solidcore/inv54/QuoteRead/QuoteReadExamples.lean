import QuoteRead

namespace Inv54.QuoteRead.Examples

open Inv51.Storage
open SolidCore.Solidity.Source (State)
open Inv54.BidPrefix

private def cell (slot key offset : Nat) : Nat :=
  (mappingBase (BitVec.ofNat 256 key) (BitVec.ofNat 256 slot) + BitVec.ofNat 256 offset).toNat

private def storeWords (state : State) (words : List (Nat × Nat)) : State :=
  words.foldl (fun s (slot, word) => s.storeSlot slot word) state

private def opened (target : Nat) (inventory : Nat := 100) : State :=
  storeWords State.empty [(0, 100000), (1, 100), (2, target), (3, inventory), (4, inventory - inventory % 21), (5, 21)]

private def firstState (target : Nat) (inventory : Nat := 100) : State :=
  storeWords (opened target inventory)
    [(6, 100), (8, 1), (18, 1),
     (cell 15 1 0, 9), (cell 15 1 1, 1), (cell 15 1 2, 84),
     (cell 17 1 0, 2^192), (cell 17 1 1, 1)]

/-- Two one-lot bids inserted at 84 and 42 on a 21-unit grid. The cheaper
    bid ranks first. With capacity one the original bid is at equality. -/
private def bookState (target : Nat) (inventory : Nat := 100) : State :=
  storeWords (firstState target inventory)
    [(6, 200), (8, 2),
     (cell 15 2 0, 11), (cell 15 2 1, 1), (cell 15 2 2, 42),
     (cell 17 1 0, 2 + 2 * 2^192), (cell 17 1 1, 2),
     (cell 17 2 0, 2^192), (cell 17 2 1, 1)]

private def firstBook : Inv51.Auction :=
  ⟨1, Inv51.encode (.node 1 84 1 .empty .empty)⟩

private def book : Inv51.Auction :=
  ⟨2, Inv51.encode (.node 1 84 1 (.node 2 42 1 .empty .empty) .empty)⟩

theorem reachable_book : Inv51.Reachable book :=
  .submit (.submit .genesis (price := 84) (lots := 1) (next := firstBook) rfl)
    (price := 42) (lots := 1) rfl

private def checkAdmissions : IO Unit := do
  for (target, inventory) in [(1, 100), (2, 100), (1, 168)] do
    let args : QuoteCut.StartArgs := ⟨100000, 100, BitVec.ofNat 256 target, BitVec.ofNat 256 inventory, 21⟩
    unless args.deadline.toNat - 1 ≥ 86400 && args.lot.toNat > 0 &&
        args.target.toNat ≤ (2^128 - 1) / args.lot.toNat && args.grid.toNat != 0 do
      throw (IO.userError "Opening guards failed")
    let some first := Inv18.PublicHistory.submitWrites mappingBase (stateMemory (opened target inventory))
          9 100 1 84 100 | throw (IO.userError "First admission failed")
    let some second := Inv18.PublicHistory.submitWrites mappingBase (stateMemory (firstState target inventory))
          11 200 1 42 200 | throw (IO.userError "Second admission failed")
    unless first.count == 1 && first.deposited == 100 &&
        second.count == 2 && second.deposited == 200 do
      throw (IO.userError "Admission deposits or IDs differ")
  IO.println "PASS: ordinary opening and two-bid admission fixtures"

private def cases : List (String × State × Word × Nat) :=
  [("prefix equals cap", bookState 1, 1, 100),
   ("prefix below cap", bookState 1, 2, 0),
   ("target binds below inventory quotient", bookState 1 168, 1, 100),
   ("inventory quotient binds", bookState 2, 1, 100),
   ("full key above uint96", bookState 1, BitVec.ofNat 256 (2^96+1), 0),
   ("settled packed byte", (bookState 1).storeSlot (cell 15 1 0) (9 + 2^160), 1, 0),
   ("finalized", (bookState 1).storeSlot 9 1, 1, 0)]

private def checkCases : IO Unit := do
  checkAdmissions
  let targetBound := stateMemory (bookState 1 168)
  let quotient := (Inv18.PublicView.readScalars targetBound).inventoryAttoRep.toNat / (bidWord targetBound 1 2).toNat
  unless quotient == 2 && packedPrefix targetBound 1 == some 1 &&
      (packedPrefix targetBound 1).map (fun ahead => if ahead < quotient then 0 else 100) == some 0 do
    throw (IO.userError "Quotient-only capacity control must give zero")
  for (label, state, key, amount) in cases do
    let memory := stateMemory state
    let expected := some (SolidCore.Solidity.Source.ABI.encodeWord amount)
    unless execute memory key (packedPrefix memory) == some amount do
      throw (IO.userError s!"{label}: packed quote mismatch")
    unless blocked memory key || observedPrefix 32 state key.toNat == packedPrefix memory key do
      throw (IO.userError s!"{label}: SolidCore internal prefix mismatch")
    unless observed 32 state key.toNat == expected do
      throw (IO.userError s!"{label}: SolidCore ABI result mismatch")
    IO.println s!"PASS: {label}"

#eval checkCases

end Inv54.QuoteRead.Examples

#print axioms Inv54.QuoteRead.Examples.reachable_book
