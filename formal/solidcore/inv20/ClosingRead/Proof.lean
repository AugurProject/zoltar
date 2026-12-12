import Inv20
import Inv28
import CloseConstants

namespace ClosingRead

open Inv20

structure FeedConfig where
  challenge : Nat
  minimum : Nat
  sepolia : Bool

def window (cfg : FeedConfig) : Nat :=
  cfg.challenge + if cfg.sepolia then sepoliaValidity else ordinaryValidity

structure Attempt where
  now : Nat
  nativeFork : Nat
  finalReport : Nat
  settlementBlock : Nat
  collateral : Nat
  rep : Nat
  /-- Remaining acceptance checks and commitment of the completion tail. -/
  otherChecks : Bool

def Attempt.event (cfg : FeedConfig) (a : Attempt) : Nat × Nat × Completion :=
  (a.now, a.nativeFork, ⟨a.finalReport, cfg.challenge, a.settlementBlock, window cfg,
    a.collateral, a.rep, cfg.minimum, a.otherChecks⟩)

/-- The seconds-mode settlement guard and the callback/recovery order. -/
def Attempt.authentic (cfg : FeedConfig) (a : Attempt) : Prop :=
  a.finalReport + cfg.challenge ≤ a.settlementBlock ∧ a.settlementBlock ≤ a.now

def blank : Inv28.Canonical := ⟨0, 0, 0, 0, 0⟩

def quote (cfg : FeedConfig) (s : Inv28.Canonical) : Quote :=
  ⟨s.timestamp, s.price, s.exposureEth, s.exposureRep, Inv28.validUntil s (window cfg)⟩

def report (a : Attempt) (r : Completion) : Inv28.Report :=
  ⟨0, 0, r.quote.price, r.quote.time, a.collateral, a.rep⟩

noncomputable def canonicalStep (close : Nat) (cfg : FeedConfig) (s : Inv28.Canonical)
    (a : Attempt) : Inv28.Canonical :=
  open Classical in
  let r := (a.event cfg).2.2
  let accepted := if reportingOpen close a.now a.nativeFork true false ∧ r.accepted a.now
    then true else false
  (Inv28.complete s (report a r) cfg.minimum divider (window cfg) accepted false).canonical

theorem canonical_step (close : Nat) (cfg : FeedConfig) (s : Inv28.Canonical) (a : Attempt) :
    quote cfg (canonicalStep close cfg s a) =
      update close a.now a.nativeFork true false (quote cfg s) (a.event cfg).2.2 := by
  classical
  let r := (a.event cfg).2.2
  let gate := reportingOpen close a.now a.nativeFork true false ∧ r.accepted a.now
  change quote cfg (Inv28.complete s (report a r) cfg.minimum divider (window cfg)
    (if gate then true else false) false).canonical =
      (if gate ∧ s.timestamp < r.quote.time then r.quote else quote cfg s)
  by_cases admitted : gate
  · rw [ite_eq_left admitted]
    rcases Nat.lt_trichotomy s.timestamp r.quote.time with newer | equal | older
    · have nonzero : r.quote.time ≠ 0 := admitted.2.2.1
      rw [ite_eq_left ⟨admitted, newer⟩, Inv28.newer_report _ _ _ _ _ false newer]
      simp only [quote, report, Inv28.validUntil, nonzero, ↓reduceIte]
      rfl
    · rw [(Inv28.equal_report _ _ _ _ _ false equal).1,
        ite_eq_right (fun h => (Nat.ne_of_lt h.2) equal)]
    · have notNewer : ¬ s.timestamp < r.quote.time := by omega
      simp [Inv28.complete, report, notNewer]
  · rw [ite_eq_right admitted, (Inv28.rejected_report _ _ _ _ _ false).1,
      ite_eq_right (fun h => admitted h.1)]

noncomputable def canonical (close : Nat) (cfg : FeedConfig) (attempts : List Attempt)
    (initial : Inv28.Canonical) : Inv28.Canonical :=
  attempts.foldl (canonicalStep close cfg) initial

theorem canonical_replay (close : Nat) (cfg : FeedConfig) (attempts : List Attempt)
    (initial : Inv28.Canonical) :
    quote cfg (canonical close cfg attempts initial) =
      replay close (quote cfg initial) (attempts.map (Attempt.event cfg)) := by
  induction attempts generalizing initial with
  | nil => rfl
  | cons a rest ih =>
    change quote cfg (canonical close cfg rest (canonicalStep close cfg initial a)) =
      replay close (update close a.now a.nativeFork true false (quote cfg initial) (a.event cfg).2.2)
        (rest.map (Attempt.event cfg))
    rw [ih, canonical_step]

/-- Pre-start attempts cannot write because the reporting gate is closed. -/
theorem selected_at_close (close : Nat) (cfg : FeedConfig) (attempts : List Attempt)
    (positive : 0 < close) (authenticated : ∀ a ∈ attempts, a.authentic cfg) :
    (canonical close cfg attempts blank).timestamp < close := by
  change (quote cfg (canonical close cfg attempts blank)).time < close
  rw [canonical_replay]
  apply selected_before_close close _ _ positive
  intro event member
  obtain ⟨a, mem, rfl⟩ := List.mem_map.mp member
  exact authenticated a mem

structure Capital where
  chosen : Nat
  indexed : Nat
  demand : Nat

/-- Pre-activation writes. A successful choice uses the same exported
    commitment in the controller total and in the imported index position. -/
inductive CapitalStep (choiceEnd lower : Nat) : Capital → Capital → Type where
  | choose (s : Capital) (now commitment : Nat) (begun : lower ≤ now) (before : now < choiceEnd) :
      CapitalStep choiceEnd lower s ⟨s.chosen + commitment, s.indexed + commitment, s.demand⟩
  | frame (s : Capital) : CapitalStep choiceEnd lower s s

inductive CapitalTrace (choiceEnd lower : Nat) : Capital → Capital → Prop where
  | empty (s : Capital) : CapitalTrace choiceEnd lower s s
  | next {s t u : Capital} : CapitalTrace choiceEnd lower s t →
      CapitalStep choiceEnd lower t u → CapitalTrace choiceEnd lower s u

theorem capital_reads (choiceEnd lower : Nat) (s : Capital)
    (history : CapitalTrace choiceEnd lower ⟨0, 0, 0⟩ s) :
    s.indexed = s.chosen ∧ s.demand = 0 := by
  have preserve {a b : Capital} (trace : CapitalTrace choiceEnd lower a b)
      (initial : a.indexed = a.chosen ∧ a.demand = 0) :
      b.indexed = b.chosen ∧ b.demand = 0 := by
    induction trace with
    | empty => exact initial
    | next _ step ih =>
      cases step with
      | choose => exact ⟨congrArg (· + _) ih.1, ih.2⟩
      | frame => exact ih
  exact preserve history ⟨rfl, rfl⟩

/-- The non-genesis child's initial fork slot, or the successful native
    fork's block timestamp used both by the guard and by the write. -/
inductive NativeRead (parent : Nat) : Nat → Type where
  | unforked : NativeRead parent 0
  | forked (blockTime : Nat) (guard : earliest parent ≤ blockTime) : NativeRead parent blockTime

structure Auction where
  lots : Nat
  lot : Nat
  inventory : Nat
  multiplier : Nat
  grid : Nat
  uncertainty : Nat

def exposure (a : Auction) (capital : Capital) : Nat :=
  oracleExposure capital.indexed capital.chosen a.lots a.lot capital.demand

def ceilDiv (n d : Nat) : Nat := (n + d - 1) / d

def conservativePrice (raw uncertainty : Nat) : Nat :=
  ceilDiv (raw * uncertaintyScale) (uncertaintyScale - uncertainty)

def floorFor (a : Auction) (raw : Nat) : Nat :=
  let price := conservativePrice raw a.uncertainty
  let base := ceilDiv (a.lot * price) pricePrecision
  let required := ceilDiv (base * a.multiplier) bps
  ceilDiv required a.grid * a.grid

noncomputable def operands (parent fork : Nat) (a : Auction) (capital : Capital) (q : Quote) :
    Nat × Nat :=
  let request := engineRequest (deadline parent) fork (exposure a capital) a.inventory a.lots q
  (request.1, request.2.elim 0 (floorFor a))

theorem eligible_operands (parent fork : Nat) (a : Auction) (capital : Capital) (q : Quote)
    (eligibleAtClose : eligible (deadline parent) fork (exposure a capital) a.inventory q) :
    operands parent fork a capital q = (a.lots, floorFor a q.price) := by
  simp [operands, engineRequest, eligibleAtClose]

def choiceDeadline (parent : Nat) : Nat := if parent = 0 then 0 else parent + choiceTime

theorem choices_closed (parent : Nat) (deployed : 0 < parent) :
    choiceDeadline parent < deadline parent := by
  have recap : 0 < recapTime := by decide
  simp [choiceDeadline, deadline, Nat.ne_of_gt deployed, Nat.add_eq_zero_iff, recap]

theorem capital_after_choices (choiceEnd lower : Nat) (s t : Capital)
    (trace : CapitalTrace choiceEnd lower s t) (closed : choiceEnd ≤ lower) : t = s := by
  induction trace with
  | empty => rfl
  | next _ step ih =>
    cases step with
    | choose _ _ begun before => omega
    | frame => exact ih

theorem native_after_close (parent fork : Nat) (native : NativeRead parent fork) :
    fork = 0 ∨ deadline parent < fork := by
  cases native with
  | unforked => exact Or.inl rfl
  | forked _ guard => exact Or.inr (cooldown parent _ guard)

theorem quote_after_close (close : Nat) (cfg : FeedConfig) (pre post : List Attempt)
    (late : ∀ a ∈ post, close ≤ a.now) :
    quote cfg (canonical close cfg (pre ++ post) blank) = quote cfg (canonical close cfg pre blank) := by
  rw [canonical, List.foldl_append, ← canonical, ← canonical, canonical_replay close cfg post]
  apply frozen_until_finalize
  intro event member
  obtain ⟨a, mem, rfl⟩ := List.mem_map.mp member
  exact late a mem

theorem close_operands (parent fork : Nat) (a : Auction) (cfg : FeedConfig)
    (atClose atFinalize : Capital) (pre post : List Attempt)
    (deployed : 0 < parent)
    (closeHistory : CapitalTrace (choiceDeadline parent) 0 ⟨0, 0, 0⟩ atClose)
    (finalHistory : CapitalTrace (choiceDeadline parent) (deadline parent) atClose atFinalize)
    (native : NativeRead parent fork)
    (late : ∀ x ∈ post, deadline parent ≤ x.now) :
    operands parent fork a atFinalize (quote cfg (canonical (deadline parent) cfg (pre ++ post) blank)) =
      operands parent 0 a atClose (quote cfg (canonical (deadline parent) cfg pre blank)) := by
  have sameCapital := capital_after_choices _ _ _ _ finalHistory (Nat.le_of_lt (choices_closed _ deployed))
  subst atFinalize
  have atCloseRead := capital_reads _ _ _ closeHistory
  let q := quote cfg (canonical (deadline parent) cfg pre blank)
  let events := post.map (Attempt.event cfg)
  have lateEvents : ∀ event ∈ events, deadline parent ≤ event.1 := by
    intro event member
    obtain ⟨x, mem, rfl⟩ := List.mem_map.mp member
    exact late x mem
  have split : quote cfg (canonical (deadline parent) cfg (pre ++ post) blank) =
      replay (deadline parent) q events := by
    rw [canonical, List.foldl_append, ← canonical, ← canonical]
    exact canonical_replay _ _ _ _
  rw [split]
  unfold operands exposure
  rw [atCloseRead.2]
  cases native with
  | unforked =>
    rw [frozen_until_finalize _ _ _ lateEvents,
      closing_exposure _ _ _ _ _ (by omega) rfl]
  | forked _ nativeGuard =>
    rw [delayed_native_close parent _ a.inventory a.lots a.lot atClose.chosen
      atClose.indexed atClose.indexed q events nativeGuard lateEvents (by omega) (by omega)]

/-- The live predicate reduces to the funded final-day condition on the
    selected canonical tuple. Its ordinary expiry never enters this condition. -/
theorem live_eligibility (parent fork : Nat) (a : Auction) (cfg : FeedConfig)
    (atClose atFinalize : Capital) (pre post : List Attempt) (deployed : 0 < parent)
    (closeHistory : CapitalTrace (choiceDeadline parent) 0 ⟨0, 0, 0⟩ atClose)
    (finalHistory : CapitalTrace (choiceDeadline parent) (deadline parent) atClose atFinalize)
    (native : NativeRead parent fork)
    (authenticated : ∀ x ∈ pre, x.authentic cfg)
    (late : ∀ x ∈ post, deadline parent ≤ x.now) :
    let q := quote cfg (canonical (deadline parent) cfg pre blank)
    eligible (deadline parent) fork (exposure a atFinalize) a.inventory
      (quote cfg (canonical (deadline parent) cfg (pre ++ post) blank)) ↔
      0 < q.time ∧ deadline parent ≤ q.time + day ∧
        atClose.chosen + a.lots * a.lot ≤ q.cashLimit ∧ a.inventory ≤ q.repLimit := by
  dsimp only
  have before := choices_closed parent deployed
  have selected := selected_at_close (deadline parent) cfg pre (by omega) authenticated
  have same := capital_after_choices _ _ _ _ finalHistory (Nat.le_of_lt before)
  obtain ⟨indexed, demand⟩ := capital_reads _ _ _ closeHistory
  rw [same, quote_after_close _ _ _ _ late, exposure,
    closing_exposure _ _ _ _ _ (Nat.le_of_eq indexed) demand]
  rw [eligible_iff, and_iff_right (native_after_close _ _ native)]
  have notFuture : (quote cfg (canonical (deadline parent) cfg pre blank)).time ≤ deadline parent :=
    Nat.le_of_lt selected
  simp only [notFuture, true_and]

theorem final_day_eligible (parent fork exposure inventory finalizedAt : Nat) (q : Quote)
    (native : NativeRead parent fork) (positive : 0 < q.time)
    (before : q.time < deadline parent) (finalDay : deadline parent ≤ q.time + day)
    (cash : exposure ≤ q.cashLimit) (rep : inventory ≤ q.repLimit)
    (expired : q.expiry ≤ finalizedAt) :
    eligible (deadline parent) fork exposure inventory q ∧
      ¬ funded finalizedAt exposure inventory true q := by
  refine ⟨(eligible_iff _ _ _ _ _).mpr
    ⟨native_after_close _ _ native, positive, by omega, finalDay, cash, rep⟩, ?_⟩
  intro fresh
  have := fresh.2.2.1 rfl
  omega

private def exampleFeed : FeedConfig := ⟨480, 1, false⟩
private def exampleUncertainty : Nat := 100000
private def protocolFee : Nat := 100
private def reporterFee : Nat := 100
private def haltMultiplier : Nat := bps
private def settlementFeeMultiplier : Nat := bps
private def priorityFee : Nat := 1
private def minimumLot : Nat := 100
private def shortfall : Nat := 100
private def inventory : Nat := 100
private def securityMultiplier : Nat := 10500

private def maxUint (bits : Nat) : Nat := 2 ^ bits - 1

private def maximumPriorityFee : Nat :=
  let maximumReport := min (maxUint 128 * bps / haltMultiplier) (maxUint 128) / 2
  let denominator := bps * (exampleUncertainty - protocolFee - reporterFee)
  let numerator := reportSecurityMultiplier * (uncertaintyScale + exampleUncertainty)
  let reportMaximum := maximumReport * denominator / numerator / disputeGas
  let settlementGas :=
    ceilDiv ((callbackGas + callbackGas / 63 + baseSettlementGas) * settlementGasBuffer) bps +
      rewardCollectionGas
  let maximumAllowance := (maxUint 96 - bountyOffset) / settlementGas
  let bountyMaximum := ceilDiv ((maximumAllowance + 1) * bps) settlementFeeMultiplier - 1
  min reportMaximum bountyMaximum

private def exampleAuction : Auction :=
  let requestedLots := max 1 (shortfall / minimumLot)
  let lot := max minimumLot (ceilDiv shortfall requestedLots)
  ⟨ceilDiv shortfall lot, lot, inventory, securityMultiplier,
    securityMultiplier / Nat.gcd securityMultiplier bps, exampleUncertainty⟩

private def edge : Nat := deadline 1 - day

-- Start the branch at choice expiry and settle the report immediately before opening.
private def edgeAttempt : Attempt :=
  ⟨edge, 0, edge - exampleFeed.challenge, edge, 2, 1, true⟩
private def exampleCapital : Capital := ⟨0, 0, 0⟩

/-- Numeric constructor guards for the oracle factory, feed and pool. -/
theorem example_constructor_bounds :
    protocolFee + reporterFee < exampleUncertainty ∧ exampleUncertainty < uncertaintyScale ∧
    0 < haltMultiplier ∧ bps ≤ settlementFeeMultiplier ∧
    30 < exampleFeed.challenge ∧ exampleFeed.challenge ≤ maxUint 48 ∧
    30 ≤ maxUint 24 ∧ protocolFee ≤ maxUint 24 ∧ reporterFee ≤ maxUint 24 ∧
    disputeMultiplierMinimum ≤ 140 ∧ 140 ≤ maxUint 16 ∧
    0 < priorityFee ∧ priorityFee ≤ maximumPriorityFee ∧
    0 < exampleFeed.minimum ∧
    exampleFeed.minimum ≤ min (((maxUint 128 + 1) * bps - 1) / haltMultiplier) (maxUint 128) ∧
    0 < minimumLot ∧ minimumLot ≤ divider * (maxUint 128 - exampleFeed.minimum) ∧
    minimumSecurityMultiplier ≤ securityMultiplier ∧ securityMultiplier ≤ maxRep * bps ∧
    0 < exampleAuction.grid ∧ exampleAuction.grid ≤ maxRep := by
  decide

private theorem edge_quote :
    quote exampleFeed (canonical (deadline 1) exampleFeed [edgeAttempt] blank) =
      (edgeAttempt.event exampleFeed).2.2.quote := by
  rw [canonical_replay]
  change update (deadline 1) edge 0 true false (quote exampleFeed blank)
    (edgeAttempt.event exampleFeed).2.2 = _
  unfold update
  have accepts :
      (reportingOpen (deadline 1) edge 0 true false ∧
        (edgeAttempt.event exampleFeed).2.2.accepted edge) ∧
      (quote exampleFeed blank).time < (edgeAttempt.event exampleFeed).2.2.quote.time := by
    unfold reportingOpen Completion.accepted
    decide
  rw [ite_eq_left accepts]

/-- The selected observation opens a fresh auction at the last permitted opening time.
    One lot skips the resizing loop, so the two funded checks use the same exposure. -/
theorem example_opening :
    let q := quote exampleFeed (canonical (deadline 1) exampleFeed [edgeAttempt] blank)
    choiceDeadline 1 ≤ edgeAttempt.finalReport ∧ minimumLot ≤ shortfall ∧
    edgeAttempt.authentic exampleFeed ∧ edgeAttempt.nativeFork = 0 ∧
    edge < deadline 1 ∧ deadline 1 - edge = day ∧
    0 < exampleAuction.lots ∧ exampleAuction.lots = 1 ∧ exampleAuction.lot = 100 ∧
    0 < exampleAuction.inventory ∧ exampleAuction.inventory ≤ maxRep ∧
    exampleAuction.lots ≤ maxUint 128 / exampleAuction.lot ∧
    q = ⟨edge, pricePrecision / 2, 100, 100, edge + window exampleFeed⟩ ∧
    funded edge (exposure exampleAuction exampleCapital) exampleAuction.inventory requireFresh q ∧
    floorFor exampleAuction q.price = 63 ∧
    0 < floorFor exampleAuction q.price ∧ floorFor exampleAuction q.price ≤ exampleAuction.inventory ∧
    floorFor exampleAuction q.price % exampleAuction.grid = 0 := by
  dsimp only
  rw [edge_quote]
  have selected : (edgeAttempt.event exampleFeed).2.2.quote =
      ⟨edge, pricePrecision / 2, 100, 100, edge + window exampleFeed⟩ := rfl
  rw [selected]
  unfold Attempt.authentic funded
  exact ⟨by decide, by decide, by decide, by decide, by decide, by decide, by decide, by decide,
    by decide, by decide, by decide, by decide, rfl, by decide, by decide, by decide, by decide,
    by decide⟩

/-- Both funding bounds bind at closing. Ordinary freshness has expired, but at
    native cooldown equality the engine receives the same cap and floor as at close. -/
theorem expired_edge_example :
    let q := quote exampleFeed (canonical (deadline 1) exampleFeed [edgeAttempt] blank)
    q.time + day = deadline 1 ∧ q.expiry ≤ deadline 1 ∧
      exposure exampleAuction exampleCapital = q.cashLimit ∧ exampleAuction.inventory = q.repLimit ∧
      eligible (deadline 1) (earliest 1) (exposure exampleAuction exampleCapital)
        exampleAuction.inventory q ∧
      ¬ funded (earliest 1) (exposure exampleAuction exampleCapital) exampleAuction.inventory requireFresh q ∧
      operands 1 0 exampleAuction exampleCapital q = (1, 63) ∧
      operands 1 (earliest 1) exampleAuction exampleCapital q = (1, 63) := by
  dsimp only
  rw [edge_quote]
  have result := final_day_eligible 1 (earliest 1) (exposure exampleAuction exampleCapital)
    exampleAuction.inventory (earliest 1) (edgeAttempt.event exampleFeed).2.2.quote
    (.forked _ (Nat.le_refl _)) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
  have atClose := final_day_eligible 1 0 (exposure exampleAuction exampleCapital)
    exampleAuction.inventory (deadline 1) (edgeAttempt.event exampleFeed).2.2.quote
    .unforked (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
  refine ⟨by decide, by decide, by decide, by decide, result.1, result.2, ?_, ?_⟩
  · rw [eligible_operands _ _ _ _ _ atClose.1]
    decide
  · rw [eligible_operands _ _ _ _ _ result.1]
    decide

#print axioms canonical_step
#print axioms canonical_replay
#print axioms selected_at_close
#print axioms capital_reads
#print axioms eligible_operands
#print axioms choices_closed
#print axioms capital_after_choices
#print axioms native_after_close
#print axioms quote_after_close
#print axioms close_operands
#print axioms live_eligibility
#print axioms final_day_eligible
#print axioms example_constructor_bounds
#print axioms example_opening
#print axioms expired_edge_example

end ClosingRead
