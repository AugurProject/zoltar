import Inv61

namespace ClaimOrder

abbrev Path := List Bool
abbrev Address := Fin (2^160)

-- Immutable price-time shape plus the engine fields read at the comparison start.
inductive Snapshot where
  | empty
  | bid (left right : Snapshot) (owner : Address) (rawLots : Nat)
      (feesRemoved : Bool) (pending owned : Nat)

def rawWeight : Snapshot → Nat
  | .empty => 0
  | .bid l r _ lots _ _ _ => rawWeight l + lots + rawWeight r

def accepted (cut start lots : Nat) : Nat :=
  min (start + lots) cut - min start cut

def project (cut : Nat) (book : Snapshot) (start : Nat := 0) : Inv61.Tree :=
  match book with
  | .empty => .empty
  | .bid l r _ lots removed pending owned =>
    let before := start + rawWeight l
    .node (project cut l start) (project cut r (before + lots))
      (if removed then 0 else accepted cut before lots) pending owned

def bidder : Snapshot → Path → Option Address
  | .empty, _ => none
  | .bid _ _ owner _ _ _ _, [] => some owner
  | .bid l _ _ _ _ _ _, false :: path => bidder l path
  | .bid _ r _ _ _ _ _, true :: path => bidder r path

def removedWeight (cut : Nat) (book : Snapshot) (start : Nat) : Nat :=
  match book with
  | .empty => 0
  | .bid l r _ lots removed _ _ =>
    let before := start + rawWeight l
    removedWeight cut l start + (if removed then accepted cut before lots else 0) +
      removedWeight cut r (before + lots)

theorem snapshot_weight (cut : Nat) (book : Snapshot) (start : Nat) :
    Inv61.weight (project cut book start) + removedWeight cut book start =
      accepted cut start (rawWeight book) := by
  induction book generalizing start with
  | empty => simp [project, removedWeight, Inv61.weight, rawWeight, accepted]
  | bid l r owner lots removed pending owned ihl ihr =>
    have hl := ihl start
    have hr := ihr (start + rawWeight l + lots)
    cases removed <;>
      simp only [project, removedWeight, Inv61.weight, rawWeight, Bool.false_eq_true,
        ↓reduceIte] <;> unfold accepted at * <;> omega

-- Projection of _pushFees followed by _removeFees. The removal flag and
-- removedLots counters are represented by zeroing just the target's weight.
def removeFees : Inv61.Tree → Path → Nat × Inv61.Tree
  | .empty, _ => (0, .empty)
  | .node l r lots pending owned, path =>
    let (left, own, right) :=
      if pending = 0 then (l, owned, r) else Inv61.split l r lots pending owned
    match path with
    | [] => (own, .node left right 0 0 0)
    | false :: tail =>
      let (amount, rest) := removeFees left tail
      (amount, .node rest right lots 0 own)
    | true :: tail =>
      let (amount, rest) := removeFees right tail
      (amount, .node left rest lots 0 own)
termination_by _ path => path.length

theorem remove_projection (t : Inv61.Tree) (path : Path) :
    removeFees t path = Inv61.detach t path := by
  induction path generalizing t with
  | nil =>
    cases t with
    | empty => simp [removeFees, Inv61.detach]
    | node l r lots pending owned =>
      by_cases zero : pending = 0 <;> simp [removeFees, Inv61.detach, zero]
  | cons side tail ih =>
    cases t with
    | empty => simp [removeFees, Inv61.detach]
    | node l r lots pending owned =>
      cases side <;> by_cases zero : pending = 0 <;>
        simp [removeFees, Inv61.detach, zero, ih]

structure State where
  engine : Inv61.Tree
  indexFees : Nat
  marked : Path → Prop

def effective (s : State) : Inv61.Tree := Inv61.credit s.engine s.indexFees

def initial (book : Snapshot) (cut indexFees : Nat) (marked : Path → Prop) : State :=
  ⟨project cut book, indexFees, marked⟩

-- A credited amount belongs to this account and this bid. It is the increment
-- at the auction-specific += write, after any ordinary owner settlement.
structure Credit where
  path : Path
  owner : Address
  amount : Nat

def mark (s : State) (path : Path) : State :=
  {s with marked := fun other => other = path ∨ s.marked other}

def winnerState (s : State) (path : Path) : State :=
  {mark s path with engine := (removeFees (effective s) path).2, indexFees := 0}

def bidPreview (s : State) (path : Path) (_unmarked : ¬ s.marked path)
    (_live : 0 < Inv61.liveLots s.engine path) : Nat :=
  Inv61.preview (effective s) path

-- Transaction projection at commit. A failed transaction has no committed step.
-- Batch slots and the materialization prefix of a successful takeover use the
-- same relation. A refund may change independent fields outside this state.
inductive Step (book : Snapshot) : State → State → Option Credit → Prop where
  | refund : Step book s s none
  | alreadyClaimed (known : bidder book path = some owner) (marked : s.marked path) :
      Step book s s none
  | loser (known : bidder book path = some owner) (fresh : ¬ s.marked path)
      (empty : Inv61.liveLots s.engine path = 0) : Step book s (mark s path) none
  | winner (known : bidder book path = some owner) (fresh : ¬ s.marked path)
      (live : 0 < Inv61.liveLots s.engine path) :
      Step book s (winnerState s path) (some ⟨path, owner, (removeFees (effective s) path).1⟩)

inductive Prefix (book : Snapshot) (start : State) : State → Prop where
  | nil : Prefix book start start
  | next : Prefix book start before → Step book before after result → Prefix book start after

theorem prefix_inputs (trace : Prefix book start current) :
    ∃ earlier : List Path,
      effective current = Inv61.after (effective start) earlier ∧
      (∀ path ∈ earlier, current.marked path) ∧
      (∀ path, start.marked path → current.marked path) := by
  induction trace with
  | nil => exact ⟨[], rfl, by simp, fun _ h => h⟩
  | @next before after result _ step ih =>
    obtain ⟨earlier, model, markers, old⟩ := ih
    cases step with
    | refund | alreadyClaimed => exact ⟨earlier, model, markers, old⟩
    | loser =>
      exact ⟨earlier, model, fun p hp => Or.inr (markers p hp), fun p hp => Or.inr (old p hp)⟩
    | @winner path owner _ _ _ =>
      refine ⟨earlier ++ [path], ?_, ?_, fun p hp => Or.inr (old p hp)⟩
      · change Inv61.credit (removeFees (effective before) path).2 0 = _
        rw [remove_projection, Inv61.credit_zero, model]
        simp [Inv61.after, List.foldl_append]
      · intro p hp
        rcases List.mem_append.mp hp with he | he
        · exact Or.inr (markers p he)
        · exact Or.inl (List.mem_singleton.mp he)

theorem epoch_claim
    (trace : Prefix book start current)
    (claim : Step book current next (some credit)) :
    bidder book credit.path = some credit.owner ∧
      credit.amount = Inv61.preview (effective start) credit.path ∧
      ∃ (fresh : ¬ current.marked credit.path) (live : 0 < Inv61.liveLots current.engine credit.path),
        credit.amount = bidPreview current credit.path fresh live ∧
        next.marked credit.path := by
  obtain ⟨earlier, model, markers, _⟩ := prefix_inputs trace
  cases claim with
  | @winner path owner _ known fresh live =>
    have absent : path ∉ earlier := fun present => fresh (markers path present)
    simp only [remove_projection]
    refine ⟨known, ?_, fresh, live, Inv61.detach_pays_preview _ _, Or.inl rfl⟩
    rw [model]
    exact Inv61.fixed_award start.engine start.indexFees earlier path absent

theorem committed_claim
    (trace : Prefix book (initial book cut award marked) current)
    (claim : Step book current next (some credit)) :
    bidder book credit.path = some credit.owner ∧
      credit.amount = Inv61.preview (Inv61.credit (project cut book) award) credit.path ∧
      ∃ (fresh : ¬ current.marked credit.path) (live : 0 < Inv61.liveLots current.engine credit.path),
        credit.amount = bidPreview current credit.path fresh live ∧
        next.marked credit.path :=
  epoch_claim trace claim

theorem same_bid_two_orders
    (left : Prefix book (initial book cut award marked) state₁)
    (right : Prefix book (initial book cut award marked) state₂)
    (claim₁ : Step book state₁ next₁ (some credit₁))
    (claim₂ : Step book state₂ next₂ (some credit₂))
    (same : credit₁.path = credit₂.path) :
    credit₁.owner = credit₂.owner ∧ credit₁.amount = credit₂.amount := by
  obtain ⟨owner₁, amount₁, _⟩ := committed_claim left claim₁
  obtain ⟨owner₂, amount₂, _⟩ := committed_claim right claim₂
  rw [same, owner₂] at owner₁
  exact ⟨Option.some.inj owner₁.symm, by rw [amount₁, amount₂, same]⟩

theorem detach_eligibility (tree : Inv61.Tree) (path other : Path) :
    Inv61.liveLots (Inv61.detach tree path).2 other =
      if path = other then 0 else Inv61.liveLots tree other := by
  induction path generalizing tree other with
  | nil =>
    cases tree with
    | empty => simp [Inv61.detach, Inv61.liveLots]
    | node l r lots pending owned =>
      cases other with
      | nil => simp [Inv61.detach, Inv61.liveLots]
      | cons side tail =>
        cases side <;> simp [Inv61.detach, Inv61.liveLots, Inv61.split]
  | cons side tail ih =>
    cases tree with
    | empty => simp [Inv61.detach, Inv61.liveLots]
    | node l r lots pending owned =>
      cases other with
      | nil => cases side <;> simp [Inv61.detach, Inv61.liveLots]
      | cons next rest =>
        cases side <;> cases next <;>
          simp [Inv61.detach, Inv61.liveLots, Inv61.split, ih]

theorem after_preserves_live (tree : Inv61.Tree) (earlier : List Path) (path : Path)
    (fresh : path ∉ earlier) :
    Inv61.liveLots (Inv61.after tree earlier) path = Inv61.liveLots tree path := by
  induction earlier generalizing tree with
  | nil => rfl
  | cons first tail ih =>
    have absent : path ≠ first ∧ path ∉ tail := by simpa using fresh
    change Inv61.liveLots (Inv61.after (Inv61.detach tree first).2 tail) path = _
    rw [ih _ absent.2, detach_eligibility, ite_eq_right (Ne.symm absent.1)]

theorem fresh_live (trace : Prefix book start current) (path : Path)
    (fresh : ¬ current.marked path) :
    Inv61.liveLots current.engine path = Inv61.liveLots start.engine path := by
  obtain ⟨earlier, model, markers, _⟩ := prefix_inputs trace
  have stable := after_preserves_live (effective start) earlier path (fun hp => fresh (markers path hp))
  rw [← model] at stable
  simpa [effective] using stable

-- The later aggregate fee balance is a new root credit on the remaining tree.
-- Its amount is the new cohort balance, not the global checkpoint amount.
def accrue (s : State) (amount : Nat) : State :=
  {s with indexFees := s.indexFees + amount}

theorem later_eligibility (s : State) (path other : Path) (amount : Nat) :
    Inv61.liveLots (effective (accrue (winnerState s path) amount)) other =
      if path = other then 0 else Inv61.liveLots s.engine other := by
  simp [effective, accrue, winnerState, remove_projection, detach_eligibility]

-- Recover the path from the credit and the remaining tree from the committed step.
theorem committed_winner_remaining (claim : Step book before remaining (some removed)) :
    remaining.engine = (Inv61.detach (effective before) removed.path).2 ∧
      remaining.indexFees = 0 ∧ remaining.marked removed.path := by
  cases claim
  exact ⟨congrArg Prod.snd (remove_projection _ _), rfl, Or.inl rfl⟩

theorem later_epoch_claim
    (first : Step book before remaining (some removed))
    (positiveCredit : 0 < amount)
    (positiveWeight : 0 < Inv61.weight remaining.engine)
    (trace : Prefix book (accrue remaining amount) current)
    (claim : Step book current next (some credit)) :
    credit.path ≠ removed.path ∧
      effective (accrue remaining amount) =
        Inv61.credit (Inv61.detach (effective before) removed.path).2 amount ∧
      0 < (accrue remaining amount).indexFees ∧
      0 < Inv61.weight (effective (accrue remaining amount)) ∧
      bidder book credit.path = some credit.owner ∧
      credit.amount =
        Inv61.preview (Inv61.credit (Inv61.detach (effective before) removed.path).2 amount) credit.path ∧
      ∃ (fresh : ¬ current.marked credit.path) (live : 0 < Inv61.liveLots current.engine credit.path),
        credit.amount = bidPreview current credit.path fresh live ∧
        next.marked credit.path := by
  obtain ⟨tree, cleared, marked⟩ := committed_winner_remaining first
  have epoch : effective (accrue remaining amount) =
      Inv61.credit (Inv61.detach (effective before) removed.path).2 amount := by
    simp [effective, accrue, tree, cleared]
  have positiveBudget : 0 < (accrue remaining amount).indexFees := by
    simpa [accrue, cleared] using positiveCredit
  have positiveEpoch : 0 < Inv61.weight (effective (accrue remaining amount)) := by
    simpa [effective, accrue] using positiveWeight
  obtain ⟨known, award, fresh, live, preview, nextMarked⟩ := epoch_claim trace claim
  obtain ⟨_, _, _, old⟩ := prefix_inputs trace
  refine ⟨fun same => fresh (same ▸ old removed.path marked), epoch, positiveBudget,
    positiveEpoch, known, ?_, fresh, live, preview, nextMarked⟩
  rw [← epoch]
  exact award

theorem final_winner_no_later_claim
    (first : Step book before remaining (some removed))
    (exhausted : Inv61.weight (Inv61.detach (effective before) removed.path).2 = 0)
    (trace : Prefix book (accrue remaining amount) current) :
    ¬ Step book current next (some credit) := by
  intro claim
  obtain ⟨tree, _, _⟩ := committed_winner_remaining first
  cases claim with
  | @winner path owner _ known fresh live =>
    have same := fresh_live trace path fresh
    have bound := Inv61.liveLots_le_weight (accrue remaining amount).engine path
    rw [← same] at bound
    change Inv61.liveLots current.engine path ≤ Inv61.weight remaining.engine at bound
    rw [tree, exhausted] at bound
    omega

private def twoBids : Snapshot :=
  .bid (.bid .empty .empty 0 1 false 0 0) .empty 1 1 false 0 0

private def beforeFirst : State := initial twoBids 2 5 (fun _ => False)

private def afterFirst : State := winnerState beforeFirst [false]

private theorem firstClaim : Step twoBids beforeFirst afterFirst (some ⟨[false], 0, 2⟩) := by
  have step := Step.winner (book := twoBids) (s := beforeFirst) (path := [false]) (owner := 0)
    rfl (fun h => h) (by decide)
  simpa [afterFirst, beforeFirst, twoBids, initial, project, rawWeight, accepted, effective,
    remove_projection, Inv61.detach, Inv61.credit, Inv61.split, Inv61.partition, Inv61.weight] using step

private def laterStart : State := accrue afterFirst 5

private theorem secondClaim : Step twoBids laterStart (winnerState laterStart []) (some ⟨[], 1, 8⟩) := by
  have step := Step.winner (book := twoBids) (s := laterStart) (path := []) (owner := 1)
    rfl (by simp [laterStart, afterFirst, accrue, winnerState, mark, beforeFirst, initial])
    (by simp [laterStart, afterFirst, accrue, winnerState, beforeFirst, twoBids, initial, project,
      rawWeight, accepted, effective, remove_projection, Inv61.detach, Inv61.credit,
      Inv61.split, Inv61.partition, Inv61.weight, Inv61.liveLots])
  simpa [laterStart, afterFirst, accrue, winnerState, beforeFirst, twoBids, initial, project,
    rawWeight, accepted, effective, remove_projection, Inv61.detach, Inv61.credit,
    Inv61.split, Inv61.partition, Inv61.weight] using step

-- The initial root preview is 3. The next 5 units go to the sole remaining bid.
theorem later_credit_example :
    Inv61.preview (effective beforeFirst) [] = 3 ∧
      8 = Inv61.preview (Inv61.credit (Inv61.detach (effective beforeFirst) [false]).2 5) [] := by
  have remaining : 0 < Inv61.weight afterFirst.engine := by
    simp [afterFirst, winnerState, beforeFirst, twoBids, initial, project, rawWeight, accepted,
      effective, remove_projection, Inv61.detach, Inv61.credit, Inv61.split, Inv61.partition, Inv61.weight]
  obtain ⟨_, _, _, _, _, award, _⟩ := later_epoch_claim firstClaim (amount := 5) (by decide) remaining
    Prefix.nil secondClaim
  refine ⟨?_, award⟩
  simp [beforeFirst, twoBids, initial, project, rawWeight, accepted, effective, Inv61.credit,
    Inv61.preview, Inv61.split, Inv61.partition, Inv61.weight]

theorem final_winner_example (amount : Nat) (trace : Prefix twoBids
    (accrue (winnerState laterStart []) amount) current) :
    ¬ Step twoBids current next (some credit) := by
  apply final_winner_no_later_claim secondClaim _ trace
  simp [laterStart, afterFirst, accrue, winnerState, beforeFirst, twoBids, initial, project,
    rawWeight, accepted, effective, remove_projection, Inv61.detach, Inv61.credit,
    Inv61.split, Inv61.partition, Inv61.weight]

#print axioms snapshot_weight
#print axioms committed_winner_remaining
#print axioms later_epoch_claim
#print axioms final_winner_no_later_claim
#print axioms later_credit_example
#print axioms final_winner_example
#print axioms remove_projection
#print axioms prefix_inputs
#print axioms epoch_claim
#print axioms committed_claim
#print axioms same_bid_two_orders
#print axioms fresh_live
#print axioms later_eligibility

end ClaimOrder
