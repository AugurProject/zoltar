import Inv54Catalogue

set_option autoImplicit false

namespace Inv54.Lifecycle
open Inv51

/-- Single controller and its immutable engine, after successful opening.
    The controller and engine agree on these terms at start. -/
structure Terms where
  deadline : Nat
  lotValue : Nat
  cap : Nat
  inventory : Nat
  grid : Nat
  authority : Nat

/-- A projection of one mapping entry; the Entry includes the mapping key. -/
structure Target where
  entry : Entry
  owner : Nat

structure OpenState where
  book : Auction
  settled : Bool

structure ClosedState where
  prior : OpenState
  recordedLots : Nat

/-- The public engine view also works in the interval between the deadline
    and finalization. The prefix argument is the return of _bidPrefix. -/
def earlyQuote (terms : Terms) (target : Target) (finalized settled : Bool)
    (ahead : Nat) : Nat :=
  if finalized || target.owner == 0 || settled then 0
  else if ahead < min terms.cap (terms.inventory / target.entry.2.1) then 0
  else target.entry.2.2 * terms.lotValue

/-- Successful branch of the controller refund wrapper before finalization.
    The wrapper forwards its own caller as the bidder. -/
def refund (terms : Terms) (target : Target) (s : OpenState)
    (sender recipient ahead : Nat) : Option (Nat × OpenState) :=
  let amount := earlyQuote terms target false s.settled ahead
  if sender = target.owner ∧ s.settled = false ∧ recipient ≠ 0 ∧ amount ≠ 0 then
    some (amount, { s with settled := true })
  else none

/-- Subsequent admissions project only to a change in the book. -/
def OpenState.withBook (s : OpenState) (book : Auction) : OpenState :=
  { s with book := book }

def closeCap (terms : Terms) (eligible : Bool) : Nat :=
  if eligible then terms.cap else 0

def closeFloor (eligible : Bool) (quoteFloor : Nat) : Nat :=
  if eligible then quoteFloor else 0

theorem closeCap_le (terms : Terms) (eligible : Bool) : closeCap terms eligible ≤ terms.cap := by
  cases eligible <;> simp [closeCap]

/-- Opened branch of controller finalize and fresh engine preview/write.
    fundedLots is the return of _fundedLots when the cap is nonzero. -/
def finalize (terms : Terms) (s : OpenState) (sender now : Nat)
    (eligible : Bool) (quoteFloor fundedLots : Nat) : Option ClosedState :=
  let cap := closeCap terms eligible
  let floor := closeFloor eligible quoteFloor
  if sender = terms.authority ∧ terms.deadline ≤ now ∧ cap ≤ terms.cap ∧
      floor % terms.grid = 0 then
    some ⟨s, if cap = 0 then 0 else fundedLots⟩
  else none

/-- First projection is the bidder returned by public bidPosition.
    The same fill is used by previewBid even for a settled bid. -/
def bidPosition (target : Target) (s : ClosedState) (ahead : Nat) : Option (Nat × Nat) :=
  if target.owner = 0 then none
  else some (target.owner,
    min (ahead + target.entry.2.2) s.recordedLots - min ahead s.recordedLots)

private theorem quote_open (terms : Terms) (target : Target) (existsBid : target.owner ≠ 0)
    (ahead : Nat) :
    earlyQuote terms target false false ahead =
      openRefund target.entry ahead terms.lotValue terms.cap terms.inventory := by
  simp [earlyQuote, openRefund, capacity, existsBid]

/-- First catalogue clause at the public view for an existing unsettled bid.
    The counterfactual uses the same book and the opening cap at floor zero. -/
theorem quote_eligibility (terms : Terms) (target : Target) (book : Auction)
    (history : Extension genesis book) (member : target.entry ∈ book.root.erase.entries)
    (existsBid : target.owner ≠ 0) (lotPos : 0 < terms.lotValue)
    (ahead : Nat) (prefixRead : bidPrefix target.entry book.root = some ahead) :
    0 < earlyQuote terms target false false ahead ↔
      closeFill book.root target.entry ahead terms.cap terms.inventory 0 = 0 := by
  obtain ⟨_, _, nowPrefix, _, iffZero, _⟩ :=
    catalogue history (.refl : Extension book book) target.entry member
      terms.lotValue terms.cap terms.inventory terms.cap 0 lotPos (Nat.le_refl _)
  rw [prefixRead] at nowPrefix
  cases nowPrefix
  rw [quote_open terms target existsBid]
  exact iffZero

/-- Compose successful public refund, admissions and close for the same
    auction and mapping entry. The three traversal premises are the interface
    with the decoded book: two prefix reads and the nonzero-cap funded read. -/
theorem refund_then_position (terms : Terms) (target : Target) (s paid : OpenState)
    (later : Auction) (closed : ClosedState)
    (history : Extension genesis s.book) (member : target.entry ∈ s.book.root.erase.entries)
    (extension : Extension paid.book later) (lotPos : 0 < terms.lotValue)
    (bidder recipient ahead amount closer now : Nat) (eligible : Bool)
    (quoteFloor fundedLots after : Nat)
    (prefixNow : bidPrefix target.entry s.book.root = some ahead)
    (prefixLater : bidPrefix target.entry later.root = some after)
    (fundedRead : closeCap terms eligible ≠ 0 →
      fundedLots = funded (closeCap terms eligible) terms.inventory
        (closeFloor eligible quoteFloor) later.root 0)
    (refundSuccess : refund terms target s bidder recipient ahead = some (amount, paid))
    (closeSuccess : finalize terms (paid.withBook later) closer now eligible quoteFloor fundedLots =
      some closed) :
    amount = target.entry.2.2 * terms.lotValue ∧
    paid.book = s.book ∧ closed.prior.settled = true ∧
    closed.recordedLots =
      closeCount later.root (closeCap terms eligible) terms.inventory (closeFloor eligible quoteFloor) ∧
    bidPosition target closed after = some (bidder, 0) := by
  simp only [refund] at refundSuccess
  split at refundSuccess
  · rename_i guard
    have ⟨owner, unsettled, _, positive⟩ := guard
    cases refundSuccess
    have existsBid : target.owner ≠ 0 := by
      intro missing
      simp [earlyQuote, missing] at positive
    have full : earlyQuote terms target false s.settled ahead = target.entry.2.2 * terms.lotValue := by
      simp only [unsettled, quote_open terms target existsBid] at positive ⊢
      unfold openRefund at positive ⊢
      split <;> simp_all
    obtain ⟨_, _, nowPrefix, laterPrefix, iffZero, persists⟩ :=
      catalogue history extension target.entry member terms.lotValue terms.cap terms.inventory
        (closeCap terms eligible) (closeFloor eligible quoteFloor) lotPos (closeCap_le terms eligible)
    rw [prefixNow] at nowPrefix
    rw [prefixLater] at laterPrefix
    cases nowPrefix
    cases laterPrefix
    have zero := persists (iffZero.mp (by
      rw [unsettled, quote_open terms target existsBid] at positive
      exact Nat.pos_of_ne_zero positive))
    simp only [finalize] at closeSuccess
    split at closeSuccess
    · cases closeSuccess
      have count : (if closeCap terms eligible = 0 then 0 else fundedLots) =
          closeCount later.root (closeCap terms eligible) terms.inventory (closeFloor eligible quoteFloor) := by
        unfold closeCount
        split
        · rfl
        · exact fundedRead (by assumption)
      refine ⟨full, rfl, rfl, count, ?_⟩
      unfold closeFill at zero
      simp only [bidPosition, ite_eq_right existsBid, count, zero, owner]
    · cases closeSuccess
  · cases refundSuccess

end Inv54.Lifecycle
