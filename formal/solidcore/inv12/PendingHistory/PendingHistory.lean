import ExportInventory

namespace Inv12.PendingHistory

open FullAllocation (Liability)
open ExportInventory (ChoiceCall Pending)
open Journal (Win)

structure Scope where
  ledger : Nat
  auction : Nat
  engine : Nat

/-- Projections of the engine book and the host ledger at a transaction boundary.
The scope fixes the storage addresses across all steps. -/
structure Storage (_scope : Scope) where
  bidCount : Nat
  bidder : Nat → Option Nat
  counter : Nat → Nat
  claimed : Nat → Bool

def update {α : Type} (read : Nat → α) (key : Nat) (value : α) : Nat → α :=
  fun i => if i = key then value else read i

/-- The selected auction's finalized fill and installed liability per bid.
Early zero reads need a local proof of permanent exclusion. -/
structure Clearing (_scope : Scope) where
  fill : Nat → Nat
  piece : Nat → Option Liability

def initial (scope : Scope) : Storage scope := ⟨0, fun _ => none, fun _ => 0, fun _ => false⟩

/-- One successful outer submit. The same caller is passed to the engine and
to the ledger registration. The returned id is the engine's next id. -/
structure Registration {scope : Scope} (before after : Storage scope) (id owner : Nat) : Prop where
  nonzeroOwner : owner ≠ 0
  nextId : id = before.bidCount + 1
  freshSlot : before.bidder id = none
  idBound : id < 2^96
  counterBound : before.counter owner + 1 < 2^64
  countWrite : after.bidCount = id
  bidWrite : after.bidder = update before.bidder id (some owner)
  counterWrite : after.counter = update before.counter owner (before.counter owner + 1)
  bitsFrame : after.claimed = before.claimed

/-- Successful materialize reads the returned BidPosition for this id from
the canonical adapter. The caller can be unrelated to the returned bidder. -/
structure BidRead {scope : Scope} (s : Storage scope) (id owner : Nat) : Prop where
  ownerRead : s.bidder id = some owner
  nonzeroOwner : owner ≠ 0

/-- Before any zero-fill return or positive move the same bidder's uint64
counter is checked and decremented, and this id's claimed bit is set. -/
structure FirstClaim {scope : Scope} (before after : Storage scope) (id owner : Nat)
    : Prop extends BidRead before id owner where
  clear : before.claimed id = false
  positiveCounter : 0 < before.counter owner
  bookFrame : after.bidder = before.bidder
  countFrame : after.bidCount = before.bidCount
  counterWrite : after.counter = update before.counter owner (before.counter owner - 1)
  bitWrite : after.claimed = update before.claimed id true

/-- The returned fill takes the early return. A pre-finalization zero read
must also be zero at clearing because the bid was permanently excluded. -/
structure ZeroRead {scope : Scope} (clearing : Clearing scope) (id filled : Nat) : Prop where
  localZero : filled = 0
  stable : clearing.fill id = filled

/-- A positive first claim commits the Delivery witness from this same call. -/
structure WinningRead {scope : Scope} (clearing : Clearing scope) (win : Win)
    (id owner filled : Nat) : Prop where
  idRead : win.bid = id
  ownerRead : win.piece.owner = owner
  lotsRead : Inv61.liveLots win.reads.engine win.receipt.path = filled
  positive : 0 < filled
  fillRead : clearing.fill id = filled
  pieceRead : clearing.piece id = some win.piece

/-- Histories start at fresh storage. A failed outer call discards all local
writes, including earlier loop iterations. The repeat arm uses the guard,
and the frame arm covers other committed calls on these projections. -/
inductive History {scope : Scope} (clearing : Clearing scope) :
    Storage scope → List (Nat × Nat) → List Win → Prop
  | start : History clearing (initial scope) [] []
  | register {s t registrations wins id owner}
      (prior : History clearing s registrations wins) (call : Registration s t id owner) :
      History clearing t ((id, owner) :: registrations) wins
  | zero {s t registrations wins id owner filled}
      (prior : History clearing s registrations wins) (call : FirstClaim s t id owner)
      (readback : ZeroRead clearing id filled) :
      History clearing t registrations wins
  | win {s t registrations wins id owner filled} (delivery : Win)
      (prior : History clearing s registrations wins) (call : FirstClaim s t id owner)
      (readback : WinningRead clearing delivery id owner filled) :
      History clearing t registrations (delivery :: wins)
  | duplicate {s registrations wins id owner}
      (prior : History clearing s registrations wins) (readback : BidRead s id owner)
      (guard : s.claimed id = true) :
      History clearing s registrations wins
  | rollback {s registrations wins}
      (prior : History clearing s registrations wins) :
      History clearing s registrations wins
  | frame {s t registrations wins}
      (prior : History clearing s registrations wins)
      (book : t.bidder = s.bidder) (nextId : t.bidCount = s.bidCount)
      (counters : t.counter = s.counter) (bits : t.claimed = s.claimed) :
      History clearing t registrations wins

def outstanding (claimed : Nat → Bool) (owner : Nat) (registrations : List (Nat × Nat)) :=
  (registrations.filter (fun (id, bidder) => bidder == owner && !claimed id)).length

private theorem outstanding_cons (claimed : Nat → Bool) (owner id bidder : Nat)
    (registrations : List (Nat × Nat)) :
    outstanding claimed owner ((id, bidder) :: registrations) =
      if bidder == owner && !claimed id then outstanding claimed owner registrations + 1
      else outstanding claimed owner registrations := by
  simp only [outstanding, List.filter_cons]
  split <;> simp

private theorem outstanding_update {claimed : Nat → Bool} {registrations : List (Nat × Nat)}
    (id : Nat) (fresh : id ∉ registrations.map Prod.fst) (owner : Nat) :
    outstanding (update claimed id true) owner registrations =
      outstanding claimed owner registrations := by
  unfold outstanding
  congr 1
  apply List.filter_congr
  intro r mem
  have ne : r.1 ≠ id := fun eq => fresh (eq ▸ List.mem_map_of_mem mem)
  simp [update, ne]

private theorem outstanding_claim {claimed : Nat → Bool} {registrations : List (Nat × Nat)}
    {id bidder : Nat} (ids : (registrations.map Prod.fst).Nodup)
    (member : (id, bidder) ∈ registrations) (clear : claimed id = false) (owner : Nat) :
    outstanding (update claimed id true) owner registrations =
      if owner = bidder then outstanding claimed owner registrations - 1
      else outstanding claimed owner registrations := by
  obtain ⟨pre, post, rfl⟩ := List.append_of_mem member
  simp only [List.map_append, List.map_cons, List.nodup_append, List.nodup_cons] at ids
  have preFresh : id ∉ pre.map Prod.fst := fun mem => ids.2.2 _ mem _ (by simp) rfl
  have postFresh := ids.2.1.1
  have split : ∀ bits, outstanding bits owner (pre ++ (id, bidder) :: post) =
      outstanding bits owner pre + outstanding bits owner ((id, bidder) :: post) := by
    intro bits
    simp [outstanding, List.filter_append]
  rw [split, split, outstanding_update id preFresh]
  have updated := outstanding_update (claimed := claimed) id postFresh owner
  rw [outstanding_cons, outstanding_cons, updated]
  have set : update claimed id true id = true := by simp [update]
  by_cases same : owner = bidder
  · subst owner
    simp [set, clear]
  · simp [set, Ne.symm same, same]

structure Accounting {scope : Scope} (clearing : Clearing scope) (s : Storage scope)
    (registrations : List (Nat × Nat)) (wins : List Win) : Prop where
  unique : (registrations.map Prod.fst).Nodup
  book : ∀ id owner, s.bidder id = some owner ↔ (id, owner) ∈ registrations
  count : ∀ owner, outstanding s.claimed owner registrations = s.counter owner
  claimedExists : ∀ id, s.claimed id = true → ∃ owner, s.bidder id = some owner
  delivered : ∀ id, s.claimed id = true → clearing.fill id = 0 ∨
    ∃ win ∈ wins, win.bid = id ∧ clearing.piece id = some win.piece

private theorem FirstClaim.account {scope : Scope} {clearing : Clearing scope}
    {s t : Storage scope} {registrations wins id bidder}
    (prior : Accounting clearing s registrations wins) (call : FirstClaim s t id bidder)
    {nextWins : List Win} (preserve : ∀ win ∈ wins, win ∈ nextWins)
    (current : clearing.fill id = 0 ∨
      ∃ win ∈ nextWins, win.bid = id ∧ clearing.piece id = some win.piece) :
    Accounting clearing t registrations nextWins := by
  refine ⟨prior.unique, ?_, ?_, ?_, ?_⟩
  · rw [call.bookFrame]
    exact prior.book
  · intro owner
    rw [call.bitWrite, outstanding_claim prior.unique ((prior.book _ _).mp call.ownerRead) call.clear,
      prior.count, call.counterWrite]
    by_cases same : owner = bidder <;> simp [update, same]
  · intro bid claimed
    rw [call.bookFrame]
    by_cases same : bid = id
    · subst bid
      exact ⟨bidder, call.ownerRead⟩
    · exact prior.claimedExists bid (by simpa [call.bitWrite, update, same] using claimed)
  · intro bid claimed
    by_cases same : bid = id
    · simpa [same] using current
    · have old : s.claimed bid = true := by simpa [call.bitWrite, update, same] using claimed
      rcases prior.delivered bid old with zero | ⟨win, mem, winId, piece⟩
      · exact .inl zero
      · exact .inr ⟨win, preserve win mem, winId, piece⟩

theorem History.account {scope : Scope} {clearing : Clearing scope} {s registrations wins}
    (history : History clearing s registrations wins) : Accounting clearing s registrations wins := by
  induction history with
  | start =>
    exact ⟨by simp, by simp [initial], by simp [initial, outstanding], by simp [initial], by simp [initial]⟩
  | @register s t registrations wins id bidder prior call ih =>
    have fresh : id ∉ registrations.map Prod.fst := by
      intro mem
      obtain ⟨⟨bid, owner⟩, registered, same⟩ := List.mem_map.mp mem
      change bid = id at same
      subst bid
      have read := (ih.book _ _).mpr registered
      simp [call.freshSlot] at read
    have clear : s.claimed id = false := by
      cases h : s.claimed id
      · rfl
      · obtain ⟨_, read⟩ := ih.claimedExists id h
        simp [call.freshSlot] at read
    refine ⟨List.nodup_cons.mpr ⟨fresh, ih.unique⟩, ?_, ?_, ?_, ?_⟩
    · intro bid owner
      rw [call.bidWrite]
      by_cases same : bid = id
      · subst bid
        have absent : (id, owner) ∉ registrations := fun mem => fresh (List.mem_map_of_mem mem)
        simp [update, absent, eq_comm]
      · simp [update, same, ih.book, List.mem_cons, Prod.mk.injEq]
    · intro owner
      rw [call.bitsFrame, call.counterWrite]
      by_cases same : owner = bidder
      · subst owner
        simpa [outstanding, update, clear, Nat.add_comm] using ih.count bidder
      · have opposite : bidder ≠ owner := Ne.symm same
        simpa [outstanding, update, same, opposite, clear] using ih.count owner
    · intro bid claimed
      have old : s.claimed bid = true := by simpa [call.bitsFrame] using claimed
      have different : bid ≠ id := by
        intro same
        subst bid
        simp [clear] at old
      obtain ⟨owner, read⟩ := ih.claimedExists bid old
      exact ⟨owner, by simp [call.bidWrite, update, different, read]⟩
    · rw [call.bitsFrame]
      exact ih.delivered
  | zero _ call readback ih =>
    exact call.account ih (fun _ mem => mem) (.inl (readback.stable.trans readback.localZero))
  | win delivery _ call readback ih =>
    exact call.account ih (fun _ mem => List.mem_cons_of_mem _ mem)
      (.inr ⟨delivery, List.Mem.head _, readback.idRead, readback.pieceRead⟩)
  | duplicate _ _ _ ih | rollback _ ih => exact ih
  | frame _ book _ counters bits ih =>
    exact ⟨ih.unique, by rw [book]; exact ih.book, by rw [bits, counters]; exact ih.count,
      by rw [bits, book]; exact ih.claimedExists, by rw [bits]; exact ih.delivered⟩

/-- Cut liability readbacks join the selected engine's owner and positive fill
to the installed piece. Delivery alignment transports the same committed win
to the freeze suffix's delivery log. -/
structure ExportRead {scope : Scope} {physical : ExportInventory.Storage}
    (clearing : Clearing scope) (s : Storage scope) (call : ChoiceCall physical)
    (pieces : List Liability) (delivered : List Nat) (wins : List Win) : Prop where
  guard : s.counter call.owner = call.pending
  piece : ∀ p ∈ pieces, p.owner = call.owner → ∀ id, p.bid = some id →
    s.bidder id = some p.owner ∧ clearing.piece id = some p ∧ 0 < clearing.fill id
  suffix : ∀ win ∈ wins, win.piece ∈ pieces → win.bid ∈ delivered

def pendingAtExport {scope : Scope} {physical : ExportInventory.Storage}
    {clearing : Clearing scope} {s : Storage scope} {registrations wins pieces delivered}
    (call : ChoiceCall physical) (history : History clearing s registrations wins)
    (readback : ExportRead clearing s call pieces delivered wins) : Pending call pieces delivered where
  registrations := registrations
  claimed := s.claimed
  count := (history.account.count call.owner).trans readback.guard
  registered p mem owner id bid :=
    (history.account.book _ _).mp (readback.piece p mem owner id bid).1
  deliveredIfClaimed p mem owner id bid claimed := by
    obtain ⟨_, piece, positive⟩ := readback.piece p mem owner id bid
    rcases history.account.delivered id claimed with zero | ⟨win, recorded, same, exactPiece⟩
    · omega
    · have equal := Option.some.inj (exactPiece.symm.trans piece)
      simpa only [same] using readback.suffix win recorded (equal.symm ▸ mem)

#print axioms History.account
#print axioms pendingAtExport

end Inv12.PendingHistory
