import BoundSource

namespace Inv28.ObservationWrites

/-- Positive accepted slice of the shared completion. A failed gate produces
    no successful trace. The trace projects away noncanonical bookkeeping. -/
def runAccepted (s : Storage) (i : Input) : Option (List Event) := do
  if ¬ routeReady i ∨ i.processing = true ∨ i.outcome ≠ 0 ∨ i.ceiling < i.baseFee then
    none
  else
    let (timestamp, price) ← i.validated
    if timestamp < s slots.timestamp then none
    else
      let dispatch := Event.operations i.reportId i.sponsor
      if s slots.timestamp < timestamp then
        if checkedWrites s slots i divider (window i) timestamp then
          some (newerTrace s i timestamp price ++ [dispatch])
        else none
      else some [dispatch]

def expiry (s : Storage) (i : Input) : Option Nat :=
  let value := validUntil (project slots s) (window i)
  if value < 2 ^ 256 then some value else none

def ready (i : Input) : Prop :=
  routeReady i ∧ i.processing = false ∧ i.outcome = 0 ∧ i.baseFee ≤ i.ceiling

theorem equal_time_frame (s : Storage) (i : Input) (timestamp price : Nat)
    (accepted : i.validated = some (timestamp, price)) (equal : s slots.timestamp = timestamp)
    (events : List Event) (success : runAccepted s i = some events) :
    events = [.operations i.reportId i.sponsor] ∧
    replay s events = s ∧ expiry (replay s events) i = expiry s i := by
  simp [runAccepted, accepted, equal] at success
  simp [← success.2, replay, applyEvent]

theorem newer_write_trace (s : Storage) (i : Input) (timestamp price : Nat)
    (accepted : i.validated = some (timestamp, price)) (newer : s slots.timestamp < timestamp)
    (events : List Event) (success : runAccepted s i = some events) :
    checkedWrites s slots i divider (window i) timestamp ∧
    events =
      [.write slots.eth ((i.amount1 - i.minimum) * 100),
       .write slots.rep (i.amount2 * 100),
       .write slots.epoch (s slots.epoch + 1),
       .write slots.timestamp timestamp,
       .write slots.price price,
       .checkpoint price (timestamp + window i) (s slots.epoch + 1) i.uncertainty,
       .operations i.reportId i.sponsor] := by
  simp [runAccepted, accepted, Nat.not_lt_of_ge (Nat.le_of_lt newer), newer] at success
  exact ⟨success.2.1, by simpa [newerTrace, divider] using success.2.2.symm⟩

theorem newer_runs (s : Storage) (i : Input) (timestamp price : Nat)
    (entry : ready i) (accepted : i.validated = some (timestamp, price))
    (newer : s slots.timestamp < timestamp)
    (checked : checkedWrites s slots i divider (window i) timestamp) :
    runAccepted s i =
      some (newerTrace s i timestamp price ++ [.operations i.reportId i.sponsor]) := by
  obtain ⟨route, processing, pending, fee⟩ := entry
  simp [runAccepted, route, processing, pending, Nat.not_lt_of_ge fee, accepted,
    Nat.not_lt_of_ge (Nat.le_of_lt newer), newer, checked]

theorem equal_time_runs (s : Storage) (i : Input) (timestamp price : Nat)
    (entry : ready i) (accepted : i.validated = some (timestamp, price))
    (equal : s slots.timestamp = timestamp) :
    runAccepted s i = some [.operations i.reportId i.sponsor] := by
  obtain ⟨route, processing, pending, fee⟩ := entry
  simp [runAccepted, route, processing, pending, Nat.not_lt_of_ge fee, accepted, equal]

theorem recovery_products_fit (i : Input) (settledAt : Nat)
    (route : i.route = .recovery settledAt) (entry : routeReady i) :
    (i.amount1 - i.minimum) * divider < 2 ^ 256 ∧ i.amount2 * divider < 2 ^ 256 := by
  simp only [routeReady, route] at entry
  have collateralBound := entry.2.2.2.1
  have repBound := entry.2.2.2.2
  simp only [divider]
  omega

theorem window_fits (i : Input) (width : i.settlementTime < 2 ^ 48) :
    window i < 2 ^ 49 := by
  unfold window
  split <;> omega

theorem newer_other_slots (s : Storage) (i : Input) (timestamp price address : Nat)
    (eth : address ≠ slots.eth) (rep : address ≠ slots.rep)
    (epoch : address ≠ slots.epoch) (time : address ≠ slots.timestamp)
    (lastPrice : address ≠ slots.price) :
    replay s (newerTrace s i timestamp price ++ [.operations i.reportId i.sponsor]) address =
      s address := by
  simp [newerTrace, replay, applyEvent, eth, rep, epoch, time, lastPrice]

theorem accepted_correspondence (s : Storage) (i : Input) (timestamp price : Nat)
    (accepted : i.validated = some (timestamp, price))
    (events : List Event) (success : runAccepted s i = some events) :
    observe slots s events =
      complete (project slots s) (report i timestamp price) i.minimum divider (window i)
        true false := by
  rcases Nat.lt_trichotomy (s slots.timestamp) timestamp with newer | equal | older
  · obtain ⟨_, trace⟩ := newer_write_trace s i timestamp price accepted newer events success
    rw [trace, newer_report (project slots s) (report i timestamp price) _ _ _ false newer]
    simp [observe, project, report, replay, applyEvent, checkpointOf, operationsOf, slots, divider]
  · obtain ⟨trace, _, _⟩ := equal_time_frame s i timestamp price accepted equal events success
    rw [trace, (equal_report (project slots s) (report i timestamp price) _ _ _ false equal).1]
    rfl
  · simp [runAccepted, accepted, older] at success

theorem newer_expiry (s : Storage) (i : Input) (timestamp price : Nat)
    (accepted : i.validated = some (timestamp, price)) (newer : s slots.timestamp < timestamp)
    (events : List Event) (success : runAccepted s i = some events) :
    expiry (replay s events) i = some (timestamp + window i) := by
  obtain ⟨checked, trace⟩ := newer_write_trace s i timestamp price accepted newer events success
  have nonzero : timestamp ≠ 0 := by omega
  have fits : timestamp + window i < 2 ^ 256 := by
    have := checked.1
    omega
  simp [trace, expiry, validUntil, replay, applyEvent, project, slots, nonzero, fits]

theorem checked_word_values (s : Storage) (i : Input) (timestamp : Nat)
    (checked : checkedWrites s slots i divider (window i) timestamp) :
    (timestamp + window i) % (2 ^ 48) = timestamp + window i ∧
    ((i.amount1 - i.minimum) * divider) % (2 ^ 256) = (i.amount1 - i.minimum) * divider ∧
    (i.amount2 * divider) % (2 ^ 256) = i.amount2 * divider ∧
    (s slots.epoch + 1) % (2 ^ 256) = s slots.epoch + 1 := by
  obtain ⟨clock, _, eth, rep, epoch⟩ := checked
  exact ⟨Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt eth, Nat.mod_eq_of_lt rep,
    Nat.mod_eq_of_lt epoch⟩

theorem first_price_both_orders (s : Storage) (a b : Input) (timestamp priceA priceB : Nat)
    (acceptedA : a.validated = some (timestamp, priceA))
    (acceptedB : b.validated = some (timestamp, priceB))
    (newer : s slots.timestamp < timestamp) (different : priceA ≠ priceB)
    (firstA firstB secondA secondB : List Event)
    (runA : runAccepted s a = some firstA) (runB : runAccepted s b = some firstB)
    (runBA : runAccepted (replay s firstB) a = some secondA)
    (runAB : runAccepted (replay s firstA) b = some secondB) :
    replay (replay s firstA) secondB = replay s firstA ∧
    replay (replay s firstB) secondA = replay s firstB ∧
    (replay s firstA) slots.price ≠ (replay s firstB) slots.price := by
  have stateA := congrArg Completion.canonical (accepted_correspondence s a timestamp priceA
    acceptedA firstA runA)
  have stateB := congrArg Completion.canonical (accepted_correspondence s b timestamp priceB
    acceptedB firstB runB)
  rw [newer_report (project slots s) (report a timestamp priceA) _ _ _ false newer] at stateA
  rw [newer_report (project slots s) (report b timestamp priceB) _ _ _ false newer] at stateB
  have timeA : replay s firstA slots.timestamp = timestamp := congrArg Canonical.timestamp stateA
  have timeB : replay s firstB slots.timestamp = timestamp := congrArg Canonical.timestamp stateB
  have frameAB := (equal_time_frame _ b timestamp priceB acceptedB timeA secondB runAB).2.1
  have frameBA := (equal_time_frame _ a timestamp priceA acceptedA timeB secondA runBA).2.1
  have readA : replay s firstA slots.price = priceA := congrArg Canonical.price stateA
  have readB : replay s firstB slots.price = priceB := congrArg Canonical.price stateB
  exact ⟨frameAB, frameBA, by simpa [readA, readB] using different⟩

theorem checkpoint_prestate (s : Storage) (i : Input) (timestamp price : Nat)
    (accepted : i.validated = some (timestamp, price)) (newer : s slots.timestamp < timestamp)
    (events : List Event) (success : runAccepted s i = some events) :
    ∃ writes, events = writes ++
      [.checkpoint price (timestamp + window i) (replay s writes slots.epoch) i.uncertainty,
        .operations i.reportId i.sponsor] ∧
      project slots (replay s writes) =
        ⟨price, s slots.epoch + 1, timestamp,
          (i.amount1 - i.minimum) * divider, i.amount2 * divider⟩ := by
  obtain ⟨_, trace⟩ := newer_write_trace s i timestamp price accepted newer events success
  refine ⟨(newerTrace s i timestamp price).take 5, ?_, ?_⟩
  · rw [trace]
    simp [newerTrace, divider, replay, applyEvent, slots]
  · simp [newerTrace, project, replay, applyEvent, slots]

theorem profitable_subtraction (i : Input) (roundedExposure : Nat)
    (profitable : i.minimum + roundedExposure ≤ i.amount1) :
    i.amount1 - i.minimum + i.minimum = i.amount1 := by omega

#print axioms equal_time_frame
#print axioms newer_write_trace
#print axioms newer_runs
#print axioms equal_time_runs
#print axioms recovery_products_fit
#print axioms window_fits
#print axioms newer_other_slots
#print axioms accepted_correspondence
#print axioms newer_expiry
#print axioms checked_word_values
#print axioms first_price_both_orders
#print axioms checkpoint_prestate
#print axioms profitable_subtraction

end Inv28.ObservationWrites
