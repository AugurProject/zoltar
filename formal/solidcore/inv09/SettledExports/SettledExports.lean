import OrderHistory
import PendingHistory

namespace Inv09.SettledExports

open PositionStorage (Store)
open ReadyRead ReservationHistory OrderHistory
open Inv12.ExportInventory (Account ChoiceCall settled_key)

open Inv12.PendingHistory (Scope Clearing FirstClaim ZeroRead WinningRead ExportRead pendingAtExport)

abbrev Physical := Inv12.ExportInventory.Storage

structure Request where
  id : Nat
  key : Nat
  reduction : Nat
  deriving DecidableEq

def request (id : Nat) (a : Account) : Option Request :=
  if id = 0 ∨ a.batch = 0 ∨ a.commitment ≤ a.remaining then none
  else some ⟨id, a.order, a.commitment - a.remaining⟩

def observe (s : Physical) (owner : Nat) : Option Request :=
  request (s.slot owner) (s.accountOf (s.slot owner))

def Preserves (before after : Physical) : Prop :=
  ∀ owner, observe after owner = observe before owner

/-- Claim can expose lazy retirement and clear a dead slot. Accounts here
use the previewed live commitment, so realizing lazy state frames them. -/
structure Settlement (before after : Physical) (owner : Nat) : Prop where
  accounts : ∀ id, after.accountOf id = before.accountOf id
  slot : after.slot = Inv12.PendingHistory.update before.slot owner (before.key owner)

theorem Settlement.preserves {before after owner} (h : Settlement before after owner) :
    Preserves before after := by
  intro other
  by_cases same : other = owner
  · subst other
    have read : after.slot owner = before.key owner := by
      simp [h.slot, Inv12.PendingHistory.update]
    rw [observe, read, h.accounts, Inv12.ExportInventory.Storage.key]
    by_cases zero : before.slot owner = 0
    · simp [observe, request, zero]
    by_cases dead : (before.accountOf (before.slot owner)).commitment = 0
    · simp [observe, request, dead]
    · simp [observe, zero, dead]
  · simp [observe, h.slot, Inv12.PendingHistory.update, same, h.accounts]

/-- Receiver operands before reinsertion. A queued receiver receives the
same increment on each side of its requested reduction. -/
def addShare (a : Account) (rep commitment : Nat) : Account :=
  { a with
    rep := a.rep + rep
    commitment := a.commitment + commitment
    remaining := if a.batch = 0 then a.remaining else a.remaining + commitment }

theorem request_addShare (id : Nat) (a : Account) (rep commitment : Nat) :
    request id (addShare a rep commitment) = request id a := by
  by_cases active : a.batch = 0
  · simp [request, addShare, active]
  · simp [request, addShare, active, Nat.add_sub_add_right]

/-- Reinsertion clears an already fulfilled request. A positive reduction
cannot enter that arm, and neither side of the clear has a positive request. -/
def reinsert (a : Account) : Account :=
  if a.remaining ≠ 0 ∧ a.commitment ≤ a.remaining then { a with batch := 0, remaining := 0 }
  else a

theorem request_reinsert (id : Nat) (a : Account) :
    request id (reinsert a) = request id a := by
  by_cases clear : a.remaining ≠ 0 ∧ a.commitment ≤ a.remaining
  · simp [reinsert, request, clear]
  · simp [reinsert, clear]

/-- Committed move after bidder settlement. The local leaf projection is
for the whole move, including tree reinsertion and optional liquidation clear. -/
structure ShareMove (before after : Physical) (bidder cohort receiver rep commitment : Nat) : Prop where
  separate : receiver ≠ cohort
  receiverNonzero : receiver ≠ 0
  cohortBefore : (before.accountOf cohort).batch = 0
  cohortAfter : (after.accountOf cohort).batch = 0
  slots : after.slot = Inv12.PendingHistory.update before.slot bidder receiver
  untouched : ∀ id, id ≠ receiver → id ≠ cohort → after.accountOf id = before.accountOf id
  branch : (before.slot bidder = 0 ∧ (after.accountOf receiver).batch = 0 ∧
      (∀ owner, before.slot owner ≠ receiver)) ∨
    (before.slot bidder = receiver ∧ after.accountOf receiver =
      reinsert (addShare (before.accountOf receiver) rep commitment))

theorem ShareMove.preserves {before after bidder cohort receiver rep commitment}
    (h : ShareMove before after bidder cohort receiver rep commitment) : Preserves before after := by
  have move : request receiver (after.accountOf receiver) =
      request (before.slot bidder) (before.accountOf (before.slot bidder)) := by
    rcases h.branch with ⟨empty, active, _⟩ | ⟨slot, account⟩
    · simp [request, empty, active]
    · rw [slot, account, request_reinsert, request_addShare]
  intro owner
  by_cases same : owner = bidder
  · subst owner
    simpa [observe, h.slots, Inv12.PendingHistory.update] using move
  · simp only [observe, h.slots, Inv12.PendingHistory.update, ite_eq_right same]
    by_cases atCohort : before.slot owner = cohort
    · simp [atCohort, request, h.cohortBefore, h.cohortAfter]
    by_cases atReceiver : before.slot owner = receiver
    · rcases h.branch with ⟨_, _, fresh⟩ | ⟨slot, _⟩
      · exact (fresh owner atReceiver).elim
      · simpa only [atReceiver, slot] using move
    · rw [h.untouched _ atReceiver atCohort]

/-- The suffix fixes the canonical pending-history scope. Successful
first claims join the same bid read to the physical bidder writes. -/
inductive Step {scope : Scope} (clearing : Clearing scope) :
    Physical → Inv12.PendingHistory.Storage scope →
    Physical → Inv12.PendingHistory.Storage scope → Prop where
  | settle {s t bids owner} : Settlement s t owner → Step clearing s bids t bids
  | duplicate {s bids id owner} : Inv12.PendingHistory.BidRead bids id owner →
      bids.claimed id = true → Step clearing s bids s bids
  | zero {s bids next id owner filled} : FirstClaim bids next id owner →
      ZeroRead clearing id filled → Step clearing s bids s next
  | win {s settled t bids next id owner filled receiver}
      (win : Inv12.Journal.Win) :
      FirstClaim bids next id owner → WinningRead clearing win id owner filled →
      Inv12.ExportInventory.Move s t win → Settlement s settled owner →
      ShareMove settled t owner win.reads.cohortId receiver
        (filled * win.backing.repPerLot) (filled * win.backing.commitmentPerLot) →
      Step clearing s bids t next
  | register {s bids next id owner} : Inv12.PendingHistory.Registration bids next id owner →
      Step clearing s bids s next
  | frame {s t bids} :
      (∀ owner, t.slot owner = s.slot owner) →
      (∀ id, t.accountOf id = s.accountOf id) → Step clearing s bids t bids
  | rollback {s bids} : Step clearing s bids s bids

theorem Step.preserves {scope : Scope} {clearing : Clearing scope} {s bids t next}
    (step : Step clearing s bids t next) : Preserves s t := by
  cases step with
  | settle h => exact h.preserves
  | win _ _ _ _ settle move => exact fun owner => (move.preserves owner).trans (settle.preserves owner)
  | frame slots accounts => exact fun owner => by simp [observe, slots, accounts]
  | duplicate | zero | register | rollback => exact fun _ => rfl

inductive Suffix {scope : Scope} (clearing : Clearing scope)
    (cut : Physical) (initial : Inv12.PendingHistory.Storage scope) :
    Physical → Inv12.PendingHistory.Storage scope → Prop where
  | start : Suffix clearing cut initial cut initial
  | step {s bids t next} : Suffix clearing cut initial s bids →
      Step clearing s bids t next → Suffix clearing cut initial t next

theorem Suffix.common {scope : Scope} {clearing : Clearing scope} {cut initial s bids}
    (h : Suffix clearing cut initial s bids) : Preserves cut s := by
  induction h with
  | start => exact fun _ => rfl
  | step _ step ih => exact fun owner => (step.preserves owner).trans (ih owner)

/-- Only initially live, positive queued requests need the reservation
link. The source position uses the actual owner slot, even for owners
whose slots later clear or first receive an active position. -/
structure Cut (s : Physical) where
  store : Store
  points : Points
  represented : ReservationHistory.Represents store points
  distinct : ∀ a b, s.slot a ≠ 0 → s.slot a = s.slot b → a = b
  accounting : ∀ owner r, observe s owner = some r →
    order store r.id = r.key ∧ reservation store r.id = r.reduction

def Cut.source {s : Physical} (cut : Cut s) : Source :=
  ⟨cut.store, cut.points, cut.represented, s.slot, cut.distinct⟩

theorem observed_export {s : Physical} (call : ChoiceCall s)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment) :
    observe s call.owner =
      some ⟨call.settledSlot, call.returned.order, call.returned.commitment - call.returned.remaining⟩ := by
  have slot : call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, zero])
  have raw : call.settledSlot = s.slot call.owner := by
    rw [settled_key, Inv12.ExportInventory.Storage.key]
    split
    · rename_i dead
      exact (slot (by simp [settled_key, Inv12.ExportInventory.Storage.key, dead])).elim
    · rfl
  have payload := call.payloadRead
  rw [ite_eq_right slot, raw] at payload
  have active : (s.accountOf (s.slot call.owner)).batch ≠ 0 := by
    intro zero
    simp [payload, zero] at queued
  have reduction : (s.accountOf (s.slot call.owner)).remaining <
      (s.accountOf (s.slot call.owner)).commitment := by
    simpa only [payload] using positive
  have bound : s.slot call.owner ≠ 0 := raw ▸ slot
  simp [observe, request, bound, active, payload, raw, Nat.not_le.mpr reduction]

def queuedExport {s cutStorage : Physical} (cut : Cut cutStorage) (common : Preserves cutStorage s)
    (call : ChoiceCall s) (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment) : QueuedExport cut.source call.owner := by
  have found := (common call.owner).symm.trans (observed_export call queued positive)
  have cutRead := cut.accounting _ _ found
  have idRead : cutStorage.slot call.owner = call.settledSlot := by
    unfold observe request at found
    split at found
    · contradiction
    · exact congrArg Request.id (Option.some.inj found)
  have nonzero : call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, zero])
  exact ⟨call.returned.rep, call.returned.commitment, call.returned.remaining, call.returned.batch,
    Nat.pos_of_ne_zero call.coordinatorRep, queued, positive, by simpa only [Cut.source, idRead] using nonzero,
    by simpa [Cut.source, idRead] using cutRead.2⟩

theorem common_cut {s cutStorage : Physical} (cut : Cut cutStorage) (common : Preserves cutStorage s)
    (call : ChoiceCall s) (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment) :
    cut.source.position call.owner = call.settledSlot ∧ cut.source.key call.owner = call.returned.order := by
  have found := (common call.owner).symm.trans (observed_export call queued positive)
  have words := cut.accounting _ _ found
  have same : cut.source.position call.owner = call.settledSlot := by
    unfold observe request at found
    split at found
    · contradiction
    · exact congrArg Request.id (Option.some.inj found)
  exact ⟨same, by simpa [Source.key, same] using words.1⟩

/-- Same guard, physical payload and source suffix, with the piece/delivery
join needed by the inventory proof. -/
theorem pending_and_common {scope : Scope} {clearing : Clearing scope}
    {s cutStorage : Physical} {initial bids registrations wins pieces delivered}
    (cut : Cut cutStorage) (suffix : Suffix clearing cutStorage initial s bids)
    (call : ChoiceCall s)
    (history : Inv12.PendingHistory.History clearing bids registrations wins)
    (guard : ExportRead clearing bids call pieces delivered wins)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment) :
    Nonempty (Inv12.ExportInventory.Pending call pieces delivered) ∧
      cut.source.position call.owner = call.settledSlot ∧ cut.source.key call.owner = call.returned.order :=
  ⟨⟨pendingAtExport call history guard⟩, common_cut cut suffix.common call queued positive⟩

theorem fresh_import {s cutStorage : Physical} (cut : Cut cutStorage)
    (common : Preserves cutStorage s) (call : ChoiceCall s)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment)
    {owners child last points id} (history : OpenHistory cut.source owners child last points)
    (fresh : call.owner ∉ owners) (blank : order child id = 0) :
    Assignment child id call.returned.order := by
  rw [← (common_cut cut common call queued positive).2]
  exact history.import_assignment fresh (queuedExport cut common call queued positive) blank

/-- The coordinator imports this call's payload. A later call can use the
same cut and the extended child history even when its key is lower. -/
theorem import_step {s cutStorage : Physical} (cut : Cut cutStorage)
    (common : Preserves cutStorage s) (call : ChoiceCall s)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment)
    {owners child last points id updates} (history : OpenHistory cut.source owners child last points)
    (fresh : call.owner ∉ owners) (blank : order child id = 0)
    (written : Sync (assign child id call.returned.order) id
      (call.returned.commitment - call.returned.remaining) updates) :
    OpenHistory cut.source (call.owner :: owners)
      (sync (assign child id call.returned.order) id
        (call.returned.commitment - call.returned.remaining) updates)
      (max last call.returned.order)
      (updated (assign child id call.returned.order) points id
        (call.returned.commitment - call.returned.remaining)) := by
  rw [← (common_cut cut common call queued positive).2] at written ⊢
  exact history.queuedChoice fresh (queuedExport cut common call queued positive) blank written

theorem sealed_prefix {source child last points id}
    (history : SealedHistory source child last points) (room : last + 1 < capacity)
    (clear : reservation child id = 0) (bounded : bucket child capacity < Word.limit) :
    Assignment child id (last + 1) ∧
      ∃ value, queuedAhead (order (assign child id (last + 1)) id)
          (bucket (assign child id (last + 1))) 65 = some value ∧
        (value : Int) = pointPrefix points last := by
  have next := history.next (id := id) room clear
  have separate : bucketSlot capacity ≠ orderSlot id := by
    simp only [bucketSlot, orderSlot, ne_eq, PositionStorage.Address.auxiliary.injEq]
    omega
  have word : bucket (assign child id (last + 1)) capacity < Word.limit := by
    simpa [assign, bucket, PositionStorage.write, separate] using bounded
  obtain ⟨value, read⟩ := ahead_executes (id := id) next.committed.1 word
  refine ⟨next_assignment history.committed.2 room clear, value, read, ?_⟩
  simpa only [assign_order, ite_eq_left rfl, Nat.add_sub_cancel] using next.ahead read

#print axioms Settlement.preserves
#print axioms request_addShare
#print axioms request_reinsert
#print axioms ShareMove.preserves
#print axioms Step.preserves
#print axioms Suffix.common
#print axioms observed_export
#print axioms queuedExport
#print axioms common_cut
#print axioms pending_and_common
#print axioms fresh_import
#print axioms import_step
#print axioms sealed_prefix

end Inv09.SettledExports
