import Inv63Source

namespace Inv63

abbrev Owner := Nat
abbrev BidId := Nat

structure Clearing where
  filledLots : BidId → Nat
  repPerLot : Nat
  commitmentPerLot : Nat

structure Installation where
  owner : Owner
  position : Nat
  principal : Nat
  commitment : Nat

inductive Status where
  | pending
  | claimed (installation : Option Installation)

structure Bid where
  id : BidId
  owner : Owner
  status : Status

structure State where
  bids : List Bid
  count : Owner → Nat
  clearing : Option Clearing

def initial : State := ⟨[], fun _ => 0, none⟩

def contribution (owner : Owner) (bid : Bid) : Nat :=
  match bid.status with
  | .pending => if bid.owner = owner then 1 else 0
  | .claimed _ => 0

def pendingCount (owner : Owner) (bids : List Bid) : Nat :=
  (bids.map (contribution owner)).sum

def InstallationMatches (clearing : Clearing) (id : BidId) (owner : Owner) :
    Option Installation → Prop
  | none => clearing.filledLots id = 0
  | some receipt =>
    0 < clearing.filledLots id ∧ receipt.owner = owner ∧ 0 < receipt.position ∧
      receipt.principal = Source.winningAmount (clearing.filledLots id) clearing.repPerLot ∧
      receipt.commitment = Source.winningAmount (clearing.filledLots id) clearing.commitmentPerLot

def installReceipt (clearing : Clearing) (id : BidId) (owner : Owner)
    (position : Nat) : Option Installation :=
  if clearing.filledLots id = 0 then none
  else some {
    owner
    position
    principal := Source.winningAmount (clearing.filledLots id) clearing.repPerLot
    commitment := Source.winningAmount (clearing.filledLots id) clearing.commitmentPerLot }

theorem installReceipt_matches (clearing : Clearing) (id : BidId) (owner : Owner)
    (position : Nat) (live : 0 < clearing.filledLots id → 0 < position) :
    InstallationMatches clearing id owner (installReceipt clearing id owner position) := by
  by_cases zero : clearing.filledLots id = 0
  · simp [installReceipt, zero, InstallationMatches]
  · have positive := Nat.pos_of_ne_zero zero
    simp [installReceipt, zero, InstallationMatches, positive, live positive]

def BidValid (clearing : Option Clearing) (bid : Bid) : Prop :=
  match bid.status with
  | .pending => True
  | .claimed receipt =>
    ∃ result, clearing = some result ∧ InstallationMatches result bid.id bid.owner receipt

def Valid (state : State) : Prop :=
  (∀ owner, state.count owner = pendingCount owner state.bids) ∧
  (∀ bid ∈ state.bids, BidValid state.clearing bid)

inductive Event where
  | submit (id : BidId) (owner : Owner)
  | activate
  | claim (id : BidId)
  | exportChoice (owner : Owner)
  | frame

/-- Projection for one canonical capital ledger. A batch or a composed
operation expands to its ordered effects only when committed. A reverted
operation, a refund, or an unrelated operation can be represented by frame. -/
inductive Step : State → Event → State → Prop where
  | submit (state : State) (id : BidId) (owner : Owner)
      (fresh : ∀ bid ∈ state.bids, bid.id ≠ id) (openAuction : state.clearing = none)
      (room : state.count owner < Source.counterMax) :
      Step state (.submit id owner)
        { state with
          bids := ⟨id, owner, .pending⟩ :: state.bids
          count := Source.register state.count owner }
  | activate (state : State) (result : Clearing) (first : state.clearing = none) :
      Step state .activate { state with clearing := some result }
  | firstClaim (state : State) (before after : List Bid) (id : BidId) (owner : Owner)
      (result : Clearing) (position : Nat)
      (found : state.bids = before ++ ⟨id, owner, .pending⟩ :: after)
      (activated : state.clearing = some result) (canDecrement : 0 < state.count owner)
      (live : 0 < result.filledLots id → 0 < position) :
      Step state (.claim id)
        { state with
          bids := before ++ ⟨id, owner, .claimed (installReceipt result id owner position)⟩ :: after
          count := Source.unregister state.count owner }
  | repeatClaim (state : State) (id : BidId) (owner : Owner) (receipt : Option Installation)
      (found : ⟨id, owner, .claimed receipt⟩ ∈ state.bids) :
      Step state (.claim id) state
  | exportChoice (state : State) (owner : Owner) (guard : Source.mayExport state.count owner) :
      Step state (.exportChoice owner) state
  | frame (state : State) : Step state .frame state

inductive Reachable : State → Prop where
  | initial : Reachable initial
  | next : Reachable state → Step state event next → Reachable next

def bidKeys (state : State) : List (BidId × Owner) :=
  state.bids.map fun bid => (bid.id, bid.owner)

def recordSubmission (event : Event) (keys : List (BidId × Owner)) :
    List (BidId × Owner) :=
  match event with
  | .submit id owner => (id, owner) :: keys
  | _ => keys

theorem step_bid_keys {state next : State} {event : Event} (step : Step state event next) :
    bidKeys next = recordSubmission event (bidKeys state) := by
  cases step with
  | firstClaim _ _ _ _ _ _ found _ _ _ =>
    simp [bidKeys, recordSubmission, found]
  | submit | activate | repeatClaim | exportChoice | frame => rfl

inductive Trace : List Event → State → Prop where
  | initial : Trace [] initial
  | next : Trace events state → Step state event next → Trace (event :: events) next

/-- Events are newest first. Capital claims preserve identity and never erase
the registration history, including for refunded and losing bids. -/
theorem submitted_history {events : List Event} {state : State} (trace : Trace events state) :
    bidKeys state = events.foldr recordSubmission [] ∧ Reachable state := by
  induction trace with
  | initial => exact ⟨rfl, .initial⟩
  | next _ step ih =>
    exact ⟨(step_bid_keys step).trans (congrArg (recordSubmission _) ih.1), .next ih.2 step⟩

private theorem count_cons (owner : Owner) (bid : Bid) (bids : List Bid) :
    pendingCount owner (bid :: bids) = contribution owner bid + pendingCount owner bids := rfl

private theorem count_append (owner : Owner) (before after : List Bid) :
    pendingCount owner (before ++ after) =
      pendingCount owner before + pendingCount owner after := by
  induction before with
  | nil => simp [pendingCount]
  | cons bid rest ih => simp only [List.cons_append, count_cons, ih, Nat.add_assoc]

theorem preserves {state next : State} {event : Event}
    (valid : Valid state) (step : Step state event next) : Valid next := by
  obtain ⟨counts, bids⟩ := valid
  cases step with
  | submit id owner _ _ _ =>
    constructor
    · intro who
      by_cases same : who = owner
      · subst who
        simp [Source.register, count_cons, contribution, counts, Nat.add_comm]
      · simp [Source.register, count_cons, contribution, same, Ne.symm same, counts]
    · intro bid member
      rcases List.mem_cons.mp member with rfl | old
      · trivial
      · exact bids bid old
  | activate result first =>
    refine ⟨counts, ?_⟩
    intro bid member
    have old := bids bid member
    rw [first] at old
    cases status : bid.status with
    | pending => simp [BidValid, status]
    | claimed receipt => simp [BidValid, status] at old
  | firstClaim before after id owner result position found activated _ live =>
    constructor
    · intro who
      have old := counts who
      rw [found, count_append, count_cons] at old
      change Source.unregister state.count owner who =
        pendingCount who (before ++ ⟨id, owner, .claimed (installReceipt result id owner position)⟩ :: after)
      rw [count_append, count_cons]
      by_cases same : who = owner
      · subst who
        simp [Source.unregister, contribution] at old ⊢
        omega
      · simp [Source.unregister, contribution, same, Ne.symm same] at old ⊢
        omega
    · intro bid member
      change bid ∈ before ++ ⟨id, owner, .claimed (installReceipt result id owner position)⟩ :: after at member
      rcases List.mem_append.mp member with earlier | rest
      · exact bids bid (found.symm ▸ List.mem_append_left _ earlier)
      · rcases List.mem_cons.mp rest with rfl | later
        · exact ⟨result, activated, installReceipt_matches result id owner position live⟩
        · exact bids bid (found.symm ▸ List.mem_append_right _ (List.mem_cons_of_mem _ later))
  | repeatClaim | exportChoice | frame => exact ⟨counts, bids⟩

theorem reachable_valid {state : State} (reachable : Reachable state) : Valid state := by
  induction reachable with
  | initial => simp [Valid, initial, pendingCount]
  | next _ step ih => exact preserves ih step

private theorem contribution_le_count {owner : Owner} {bid : Bid} {bids : List Bid}
    (member : bid ∈ bids) : contribution owner bid ≤ pendingCount owner bids := by
  induction bids with
  | nil => simp at member
  | cons head tail ih =>
    rw [count_cons]
    rcases List.mem_cons.mp member with rfl | later
    · omega
    · have := ih later
      omega

/-- At export, every submitted bid of the exporting owner has been claimed.
For each positive fill, the receipt records the exact principal and commitment
credited to the bidder’s position at first claim. -/
theorem export_all_claimed {state next : State} {owner : Owner}
    (reachable : Reachable state) (exported : Step state (.exportChoice owner) next) :
    ∀ bid ∈ state.bids, bid.owner = owner →
      ∃ result receipt, bid.status = .claimed receipt ∧ state.clearing = some result ∧
        InstallationMatches result bid.id owner receipt := by
  obtain ⟨counts, bids⟩ := reachable_valid reachable
  cases exported with
  | exportChoice _ allowed =>
    have zero : pendingCount owner state.bids = 0 := (counts owner).symm.trans allowed
    intro bid member own
    have bound := contribution_le_count (owner := owner) member
    have valid := bids bid member
    cases status : bid.status with
    | pending => simp [contribution, status, own, zero] at bound
    | claimed receipt =>
      rw [← own]
      simp only [BidValid, status] at valid
      obtain ⟨result, closed, installed⟩ := valid
      exact ⟨result, receipt, rfl, closed, installed⟩

theorem pending_blocks_export {state next : State} {owner : Owner} {bid : Bid}
    (reachable : Reachable state) (member : bid ∈ state.bids)
    (own : bid.owner = owner) (pending : bid.status = .pending) :
    ¬ Step state (.exportChoice owner) next := by
  intro exported
  obtain ⟨_, _, claimed, _, _⟩ := export_all_claimed reachable exported bid member own
  rw [pending] at claimed
  cases claimed

theorem export_submitted_history {events : List Event} {state next : State} {owner : Owner}
    (trace : Trace events state) (exported : Step state (.exportChoice owner) next) :
    ∀ id, (id, owner) ∈ events.foldr recordSubmission [] →
      ∃ bid ∈ state.bids, bid.id = id ∧ bid.owner = owner ∧
        ∃ result receipt, bid.status = .claimed receipt ∧ state.clearing = some result ∧
          InstallationMatches result id owner receipt := by
  obtain ⟨keys, reachable⟩ := submitted_history trace
  intro id submitted
  rw [← keys] at submitted
  obtain ⟨bid, member, same⟩ := List.mem_map.mp submitted
  have sameId : bid.id = id := congrArg Prod.fst same
  have sameOwner : bid.owner = owner := congrArg Prod.snd same
  obtain ⟨result, receipt, claimed, closed, installed⟩ :=
    export_all_claimed reachable exported bid member sameOwner
  exact ⟨bid, member, sameId, sameOwner, result, receipt, claimed, closed, sameId ▸ installed⟩

#print axioms Inv63.export_submitted_history
#print axioms Inv63.submitted_history
#print axioms Inv63.pending_blocks_export
#print axioms Inv63.preserves
#print axioms Inv63.reachable_valid
#print axioms Inv63.export_all_claimed

end Inv63
