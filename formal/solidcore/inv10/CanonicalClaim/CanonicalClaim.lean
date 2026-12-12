import ClaimClockWrites

namespace Inv10.CanonicalClaim
open CommittedClaim ClaimSettlement Comparison TreeClock ReceiverHistory

structure Slots where
  last : Nat
  cohort : Nat
  owner : Nat → Nat
  floor : Nat → Nat
  penalty : Nat → Penalty

def emptySlots : Slots :=
  ⟨0, 0, fun _ => 0, fun _ => 0, fun _ => ⟨0, 0⟩⟩

def allocateOwner (s : Slots) (owner : Nat) : Slots :=
  {s with last := s.last + 1, owner := writeKey s.owner owner (s.last + 1)}

def install (s : Slots) : Slots := {s with last := s.last + 1, cohort := s.last + 1}

def settleEmpty (s : Slots) (owner : Nat) : Slots := {s with owner := writeKey s.owner owner 0}

def markMerge (s : Slots) (owner now : Nat) : Slots :=
  let id := s.owner owner
  {s with floor := writeKey s.floor id now, penalty := writeKey s.penalty id ⟨0, 0⟩}

def charge (s : Slots) (id start prior reward : Nat) : Slots :=
  {s with penalty := writeKey s.penalty id ⟨start, prior + reward⟩}

inductive Writers : Slots → Prop where
  | init : Writers emptySlots
  | newOwner {s} (run : Writers s) (owner) : Writers (allocateOwner s owner)
  | cohort {s} (run : Writers s) (first : s.cohort = 0) : Writers (install s)
  | settle {s} (run : Writers s) (owner) : Writers (settleEmpty s owner)
  | crossing {s} (run : Writers s) (owner now) (live : s.owner owner ≠ 0) :
      Writers (markMerge s owner now)
  | takeover {s} (run : Writers s) (id start prior reward)
      (issued : id ≤ s.last) (distinct : id ≠ s.cohort) :
      Writers (charge s id start prior reward)

structure Coherent (s : Slots) : Prop where
  bound : s.cohort ≤ s.last
  booked : ∀ o, s.owner o ≤ s.last
  separate : ∀ o, s.owner o ≠ 0 → s.owner o ≠ s.cohort
  unused : ∀ i, s.last < i → s.floor i = 0 ∧ s.penalty i = ⟨0, 0⟩
  clean : s.floor s.cohort = 0 ∧ s.penalty s.cohort = ⟨0, 0⟩

theorem Writers.coherent {s} (history : Writers s) : Coherent s := by
  induction history with
  | init => constructor <;> simp [emptySlots]
  | @newOwner s _ o ih =>
    constructor
    · exact Nat.le_succ_of_le ih.bound
    · intro who
      by_cases same : who = o
      · simp [allocateOwner, writeKey, same]
      · simpa [allocateOwner, writeKey, same] using Nat.le_succ_of_le (ih.booked who)
    · intro who nonzero
      by_cases same : who = o
      · have := ih.bound
        simp [allocateOwner, writeKey, same]
        omega
      · simp [allocateOwner, writeKey, same] at nonzero ⊢
        exact ih.separate who nonzero
    · exact fun i hi => ih.unused i (Nat.lt_trans (Nat.lt_succ_self _) hi)
    · exact ih.clean
  | @cohort s _ first ih =>
    refine ⟨Nat.le_refl _, fun o => Nat.le_succ_of_le (ih.booked o), ?_, ?_,
      ih.unused _ (Nat.lt_succ_self _)⟩
    · intro o _
      have := ih.booked o
      change s.owner o ≠ s.last+1
      omega
    · exact fun i hi => ih.unused i (Nat.lt_trans (Nat.lt_succ_self _) hi)
  | @settle s _ o ih =>
    refine ⟨ih.bound, ?_, ?_, ih.unused, ih.clean⟩
    · intro who
      by_cases same : who = o <;> simp [settleEmpty, writeKey, same, ih.booked]
    · intro who h
      by_cases same : who = o
      · simp [settleEmpty, writeKey, same] at h
      · simpa [settleEmpty, writeKey, same] using ih.separate who
          (by simpa [settleEmpty, writeKey, same] using h)
  | @crossing s _ o now live ih =>
    refine ⟨ih.bound, ih.booked, ih.separate, ?_, ?_⟩
    · intro i hi
      have := ih.booked o
      change s.last < i at hi
      simpa [markMerge, writeKey, show i ≠ s.owner o by omega] using ih.unused i hi
    · simpa [markMerge, writeKey, Ne.symm (ih.separate o live)] using ih.clean
  | @takeover s _ id start prior reward issued distinct ih =>
    refine ⟨ih.bound, ih.booked, ih.separate, ?_, ?_⟩
    · intro i hi
      change s.last < i at hi
      simpa [charge, writeKey, show i ≠ id by omega] using ih.unused i hi
    · simpa [charge, writeKey, Ne.symm distinct] using ih.clean

/-- At each positive claim a settled live receiver is different from the
    installed cohort, and a fresh standalone ID starts with virgin clock storage. -/
theorem claim_ids {s} (run : Writers s) (bidder) (id : s.owner bidder ≠ 0) :
    s.owner bidder ≠ s.cohort ∧ s.last+1 ≠ s.cohort ∧
    s.floor s.cohort = 0 ∧ s.penalty s.cohort = ⟨0,0⟩ ∧
    s.floor (s.last+1) = 0 ∧ s.penalty (s.last+1) = ⟨0,0⟩ := by
  have ok := run.coherent
  exact ⟨ok.separate bidder id, Nat.ne_of_gt (Nat.lt_succ_of_le ok.bound), ok.clean.1,
    ok.clean.2, ok.unused _ (Nat.lt_succ_self _)⟩

/-- Values at the accepted-report and first-seal boundaries in one ledger
    and its bound index. Operating reports update price and epoch together. -/
structure Prices where
  report : Report
  quote : Nat
  expiry : Nat
  now : Nat

def basePrices : Prices := ⟨emptyReport, 0, 0, 0⟩
def cache (s : Prices) (q expiry now : Nat) : Prices := {s with quote := q, expiry, now}
def activate (s : Prices) (now : Nat) : Prices :=
  {s with now, report := if now < s.expiry then record s.report s.quote now else s.report}
def accept (s : Prices) (q expiry now : Nat) : Prices :=
  ⟨acceptOperatingReport s.report q now s.expiry, q, expiry, now⟩

inductive Imports : Prices → Prop where
  | init : Imports basePrices
  | quote {s} (run : Imports s) (q expiry now) : Imports (cache s q expiry now)

inductive Operating : Prices → Prop where
  | root : Operating basePrices
  | activateImports {s} (run : Imports s) (now) : Operating (activate s now)
  | quote {s} (run : Operating s) (q expiry now) (later : s.now ≤ now) : Operating (accept s q expiry now)
  | frame {s} (run : Operating s) (now) (later : s.now ≤ now) : Operating {s with now}

private theorem import_report {s} (run : Imports s) : s.report = emptyReport := by
  induction run with
  | init => rfl
  | quote _ _ _ _ ih => exact ih

theorem operating_prices {s} (run : Operating s) :
    s.report.price = s.quote ∨ (s.report.epoch = 0 ∧ s.report.price = 0 ∧ s.expiry ≤ s.now) := by
  induction run with
  | root => exact Or.inl rfl
  | @activateImports s imp now =>
    by_cases valid : now < s.expiry
    · exact Or.inl (by simp [activate, valid, record])
    · exact Or.inr (by simp [activate, valid, import_report imp, emptyReport, Nat.le_of_not_gt valid])
  | quote => exact Or.inl rfl
  | frame _ _ later ih => exact ih.imp id (fun ⟨e,p,old⟩ => ⟨e,p,Nat.le_trans old later⟩)

theorem report_time {s} (run : Operating s) :
    s.report.time s.report.epoch ≤ s.now ∧ s.report.restart ≤ s.now ∧
    (s.report.epoch = 0 → s.report.price = 0) := by
  induction run with
  | root => simp [basePrices, emptyReport]
  | @activateImports s imp now =>
    by_cases valid : now < s.expiry <;> simp [activate, import_report imp, valid, record, emptyReport]
  | @quote s h q expiry now later ih =>
    refine ⟨by simp [accept, acceptOperatingReport, record], ?_, by simp [accept, acceptOperatingReport, record]⟩
    change (if s.expiry ≤ now then now else s.report.restart) ≤ now
    split
    · exact Nat.le_refl _
    · exact Nat.le_trans ih.2.1 later
  | frame _ _ later ih => exact ⟨Nat.le_trans ih.1 later, Nat.le_trans ih.2.1 later, ih.2.2⟩

def pricesOf (ctx : Context) : Prices := ⟨ctx.report, ctx.cachedPrice, ctx.validUntil, ctx.now⟩

theorem claim_clock {ctx : Context} (run : Operating (pricesOf ctx)) (receiver threshold) :
    sourceMergeClock ctx receiver threshold = mergeClock ctx.report receiver threshold ctx.now ctx.validUntil :=
  merge_clock_on_source_domain (operating_prices run) receiver threshold

/-- The state and bid list are identical. In particular the bidder calling
    its own batch keeps its actual existing position, just as a third party does. -/
theorem sender_batch (s : State) (ids : List Nat) (sender bidder : Nat) :
    claimBatch s sender ids = claimBatch s bidder ids := by
  induction ids generalizing s with
  | nil => rfl
  | cons id ids ih =>
    simp only [claimBatch]
    have same : claimOne s id sender = claimOne s id bidder := rfl
    rw [same, ih]

/-- The auction delegate installs product balances at one public ID. A
    positive winning movement subtracts that many per-lot words at the ID
    and the same lot count in the descriptor. The source price is untouched. -/
inductive Inventory (perLot : Capital) (mult : Nat) : Nat → Capital → Nat → Prop where
  | start (count) (rep : 0 < perLot.rep) (commitment : 0 < perLot.commitment)
      (divisor : 0 < mult) (aligned : mult ∣ perLot.rep * bps) :
      Inventory perLot mult count (lots count perLot) (maxPrice perLot mult)
  | move {remaining principal price} (run : Inventory perLot mult remaining principal price)
      (fill) (fits : fill ≤ remaining) :
      Inventory perLot mult (remaining-fill)
        ⟨principal.rep - fill*perLot.rep, principal.commitment - fill*perLot.commitment⟩ price

theorem inventory_words {lot mult count principal price} (run : Inventory lot mult count principal price) :
    0 < lot.rep ∧ 0 < lot.commitment ∧ 0 < mult ∧ mult ∣ lot.rep*bps ∧
    principal = lots count lot ∧ price = maxPrice lot mult := by
  induction run with
  | start _ rep commitment divisor aligned => exact ⟨rep, commitment, divisor, aligned, rfl, rfl⟩
  | move _ fill _ ih =>
    obtain ⟨r,k,m,d,eq,p⟩ := ih
    exact ⟨r,k,m,d, by simp [eq, lots, Nat.sub_mul], p⟩

/-- Only the bid lookup, positive fill, and its successful checked debit
    remain local guards. Pricing and capital premises come from the writers. -/
theorem winning {ctx : Context} {bid} (reports : Operating (pricesOf ctx))
    (inventory : Inventory ctx.auction.perLot ctx.multiplier ctx.remaining ctx.cohort.capital ctx.cohort.threshold)
    (registered : (ctx.auction.bids bid).bidder ≠ 0)
    (win : 0 < filled ctx.auction (ctx.auction.bids bid))
    (debit : filled ctx.auction (ctx.auction.bids bid) ≤ ctx.remaining) : Winning ctx bid := by
  obtain ⟨r,k,m,d,principal,price⟩ := inventory_words inventory
  exact ⟨registered, win, debit, r, k, m, d, principal, price, operating_prices reports⟩

/-- Source clock writer operands. Locals admit a value captured before
    detach/insert and reused at the post-insertion overwrite. -/
structure Epochs where
  current : Nat
  raw : Nat → Nat
  mutation : Nat → Nat
  localWord : Nat → Nat

inductive Operand where
  | zero
  | current
  | raw (key : Nat)
  | mutation (id : Nat)
  | captured (reg : Nat)
  | largest (a b : Operand)
  | predecessor (a : Operand)

def Operand.read (s : Epochs) : Operand → Nat
  | .zero => 0
  | .current => s.current
  | .raw k => s.raw k
  | .mutation id => s.mutation id
  | .captured reg => s.localWord reg
  | .largest a b => max (a.read s) (b.read s)
  | .predecessor a => a.read s - 1

def Bounded (s : Epochs) : Prop :=
  (∀ k, s.raw k ≤ s.current) ∧ (∀ i, s.mutation i ≤ s.current) ∧
  (∀ r, s.localWord r ≤ s.current)

private theorem operand_bound {s} (bound : Bounded s) (x : Operand) : x.read s ≤ s.current := by
  induction x with
  | zero => exact Nat.zero_le _
  | current => exact Nat.le_refl _
  | raw => exact bound.1 _
  | mutation => exact bound.2.1 _
  | captured => exact bound.2.2 _
  | largest _ _ a b => exact Nat.max_le.mpr ⟨a,b⟩
  | predecessor _ ih => exact Nat.le_trans (Nat.sub_le _ _) ih

inductive EpochWriters : Epochs → Prop where
  | init : EpochWriters ⟨0,fun _ => 0,fun _ => 0,fun _ => 0⟩
  | report {s} (h : EpochWriters s) : EpochWriters {s with current := s.current+1}
  | raw {s} (h : EpochWriters s) (key) (op : Operand) :
      EpochWriters {s with raw := writeKey s.raw key (op.read s)}
  | mutation {s} (h : EpochWriters s) (id) (op : Operand) :
      EpochWriters {s with mutation := writeKey s.mutation id (op.read s)}
  | capture {s} (h : EpochWriters s) (reg) (op : Operand) :
      EpochWriters {s with localWord := writeKey s.localWord reg (op.read s)}

theorem all_epochs {s} (run : EpochWriters s) : Bounded s := by
  have update {f : Nat → Nat} {n value} (old : ∀ i, f i ≤ n) (le : value ≤ n) (key i) :
      writeKey f key value i ≤ n := by
    by_cases same : i = key <;> simp [writeKey, same, old, le]
  induction run with
  | init => simp [Bounded]
  | report _ ih => exact ⟨fun k => Nat.le_succ_of_le (ih.1 k),
      fun i => Nat.le_succ_of_le (ih.2.1 i), fun r => Nat.le_succ_of_le (ih.2.2 r)⟩
  | raw _ k op ih => exact ⟨update ih.1 (operand_bound ih op) k, ih.2⟩
  | mutation _ i op ih => exact ⟨ih.1, update ih.2.1 (operand_bound ih op) i, ih.2.2⟩
  | capture _ r op ih => exact ⟨ih.1, ih.2.1, update ih.2.2 (operand_bound ih op) r⟩

theorem path_bound {s} (run : EpochWriters s) (key id) (ancestors : List Nat) :
    max ((ancestors.map s.raw).foldl max (s.raw key)) (s.mutation id) ≤ s.current := by
  have ok := all_epochs run
  have path (start) (le : start ≤ s.current) :
      (ancestors.map s.raw).foldl max start ≤ s.current := by
    induction ancestors generalizing start with
    | nil => exact le
    | cons h t ih => exact ih _ (Nat.max_le.mpr ⟨le,ok.1 h⟩)
  exact Nat.max_le.mpr ⟨path _ (ok.1 key),ok.2.1 id⟩

def slotsOf (s : State) : Slots :=
  ⟨s.context.lastId, s.context.cohortId, fun o => (s.context.owners o).id,
    fun i => (s.index i).clock.floor, s.penalties⟩

private theorem splitIdentity (c : Clock) (f : c.floor = 0) (t : c.penaltyTime = 0) (p : c.paid = 0) :
    splitClock c = c := by cases c; simp_all [splitClock]

/-- Equality with the actual touched cohort clock requires only that the
    independently indexed floor and penalty are zero. No reconstruction of
    its earlier reports or assumption about its current health is necessary. -/
theorem standalone_read {s : State} {bid caller} (ids : Writers (slotsOf s))
    (winner : Winning (context s) bid) (first : s.claimed bid = false)
    (empty : settle (bidderSlot s bid) = none) :
    let ctx := context s
    let cohort := touch ctx.cohort
    let actual := readOwner (claimOne s bid caller).2 (ctx.auction.bids bid).bidder
    (claimOne s bid caller).1 = ctx.lastId+1 ∧
    actual = readClock ctx.report ctx.now cohort (adverse ctx.report cohort.clock cohort.threshold) := by
  let ctx := context s
  let moved := runClaim ctx bid caller
  have clean := ids.coherent.clean
  have recordZero : s.penalties s.context.cohortId = ⟨0,0⟩ := clean.2
  have same := splitIdentity (touch ctx.cohort).clock clean.1
    (congrArg Penalty.started recordZero) (congrArg Penalty.amount recordZero)
  obtain ⟨newId, share, threshold, copied⟩ := standalone_frame ctx bid caller empty
  have eqClock : moved.receiver.clock = (touch ctx.cohort).clock := copied.trans same
  have writes := first_claim_writes (caller := caller) winner first
  have idEq : (claimOne s bid caller).1 = moved.id := writes.1
  have virgin : s.penalties (s.context.lastId+1) = ⟨0,0⟩ := (ids.coherent.unused _ (Nat.lt_succ_self _)).2
  have penalty : (claimOne s bid caller).2.penalties (claimOne s bid caller).1 =
      ⟨moved.receiver.clock.penaltyTime,moved.receiver.clock.paid⟩ := by
    have unchanged : (claimOne s bid caller).2.penalties = s.penalties := by
      change settle (ctx.owners (ctx.auction.bids bid).bidder) = none at empty
      simp [claimOne, first, Nat.ne_of_gt winner.positive, ctx] at empty ⊢
      rw [empty]
    rw [unchanged, idEq, newId, copied]
    exact virgin
  have cap : 0 < moved.receiver.capital.commitment := by
    rw [share]
    exact Nat.mul_pos winner.positive winner.commitment
  have nonzero : moved.id ≠ 0 := newId ▸ Nat.succ_ne_zero _
  have actual := poststate_read winner first nonzero cap penalty
  refine ⟨writes.1.trans newId, actual.trans ?_⟩
  change readClock ctx.report ctx.now moved.receiver (adverse ctx.report moved.receiver.clock moved.receiver.threshold) = _
  unfold readClock
  rw [eqClock, threshold]
  rfl

/-- An open liquidation is determined by the public observation at the
    entry cut. Both the entire getter tuple and raw penalty record survive. -/
theorem open_read {s : State} {bid caller} {receiver : Leaf}
    (ids : Writers (slotsOf s)) (winner : Winning (context s) bid) (first : s.claimed bid = false)
    (live : settle (bidderSlot s bid) = some receiver)
    (opened : (readOwner s ((context s).auction.bids bid).bidder).observation ≠ 0)
    (after : (runClaim (context s) bid caller).receiver.threshold < s.context.report.price) :
    let owner := ((context s).auction.bids bid).bidder
    let result := claimOne s bid caller
    result.1 = (s.context.owners owner).id ∧ readOwner result.2 owner = readOwner s owner ∧
      result.2.penalties result.1 = s.penalties result.1 := by
  have nonzero : (bidderSlot s bid).id ≠ 0 := by
    unfold settle at live
    split at live
    · contradiction
    · omega
  have distinct := ids.coherent.separate _ nonzero
  rw [prestate_read live] at opened
  change adverse s.context.report receiver.clock receiver.threshold ≠ 0 at opened
  have before : receiver.threshold < s.context.report.price := by
    by_cases h : s.context.report.price ≤ receiver.threshold
    · exact False.elim (opened (by simp [adverse, h]))
    · omega
  have stamped : effective receiver.clock ≠ s.context.report.epoch := by
    intro same
    exact opened (by simp [adverse, same])
  obtain ⟨selected, _, _, kept, penalty⟩ := open_receiver winner first live distinct before stamped after
  exact ⟨selected, kept, penalty⟩

/-- The two timestamp bounds and positive index epoch in a new crossing
    follow from the canonical report writer history. -/
theorem fresh_start {s : State} {bid caller} {receiver : Leaf} (history : Operating (pricesOf (context s)))
    (winner : Winning (context s) bid) (first : s.claimed bid = false)
    (live : settle (bidderSlot s bid) = some receiver)
    (latest : effective receiver.clock = s.context.report.epoch)
    (bad : (runClaim (context s) bid caller).receiver.threshold < s.context.report.price) :
    let ctx := context s
    let owner := (ctx.auction.bids bid).bidder
    let new := readOwner (claimOne s bid caller).2 owner
    new.observation = ctx.report.epoch ∧ new.auctionStart = ctx.now ∧
    new.displayStart = ctx.now ∧ new.paid = 0 ∧ new.elapsed = 0 := by
  let ctx := context s
  let m := (runClaim ctx bid caller).receiver
  obtain ⟨seen, restarted, zero⟩ := report_time history
  change ctx.report.epoch = 0 → ctx.report.price = 0 at zero
  have positive : 0 < ctx.report.epoch := by
    by_cases eq : ctx.report.epoch = 0
    · have h := zero eq
      change m.threshold < ctx.report.price at bad
      omega
    · omega
  have written := (merge_frame ctx bid caller live).2.2.2
  have clock : m.clock = mergeClock ctx.report receiver.clock m.threshold ctx.now ctx.validUntil :=
    written.trans (claim_clock history ..)
  have ⟨obs, display, paid, elapsed⟩ := newly_distressed ctx.report receiver.clock m.threshold
    ctx.now ctx.validUntil latest positive bad seen restarted
  have read := (ClaimComparison.merged_read (caller := caller) winner first live).2
  dsimp only at read ⊢
  rw [read]
  change (readClock ctx.report ctx.now m (adverse ctx.report m.clock m.threshold)).observation = _ ∧ _
  unfold readClock
  rw [clock, obs]
  simp only [Nat.ne_of_gt positive, ite_false]
  change effective receiver.clock = ctx.report.epoch at latest
  change m.threshold < ctx.report.price at bad
  change ctx.report.time ctx.report.epoch ≤ ctx.now at seen
  have auction : auctionStart ctx.report
      (mergeClock ctx.report receiver.clock m.threshold ctx.now ctx.validUntil) ctx.report.epoch = ctx.now := by
    simp [auctionStart, mergeClock, latest, bad, Nat.not_le.mpr bad, Nat.max_eq_right seen]
  exact ⟨rfl, auction, display, paid, (elapsed _).trans (Nat.sub_self _)⟩

/-- Supply actual raw slot and ancestor reads; the universal bound on
    their maximum no longer needs a pre-existing receiver-history certificate. -/
theorem healthy_clear {s : State} {bid caller} {receiver : Leaf} {tags : Epochs} (key id : Nat) (ancestors : List Nat)
    (epochs : EpochWriters tags) (epoch : tags.current = s.context.report.epoch)
    (observed : receiver.clock.observed = (ancestors.map tags.raw).foldl max (tags.raw key))
    (mutation : receiver.clock.mutation = tags.mutation id)
    (win : Winning (context s) bid) (first : s.claimed bid = false)
    (live : settle (bidderSlot s bid) = some receiver)
    (healthy : s.context.cachedPrice ≤ (runClaim (context s) bid caller).receiver.threshold)
    (fresh : s.context.now < s.context.validUntil) :
    let ctx := context s
    let out := (runClaim ctx bid caller).receiver
    let actual := readOwner (claimOne s bid caller).2 (ctx.auction.bids bid).bidder
    effective out.clock = ctx.report.epoch ∧ actual.observation = 0 ∧ actual.auctionStart = 0 ∧
      actual.displayStart = 0 ∧ actual.elapsed = 0 := by
  have bound : effective receiver.clock ≤ s.context.report.epoch := by
    rw [effective, observed, mutation, ← epoch]
    exact path_bound epochs key id ancestors
  exact (ClaimComparison.healthy_claim_read win first live bound healthy fresh).2

private theorem lostStamp (ctx : Context) (c : Clock) (threshold)
    (was : effective c = ctx.report.epoch)
    (lost : effective (sourceMergeClock ctx c threshold) ≠ ctx.report.epoch) :
    let new := sourceMergeClock ctx c threshold
    effective new+1 = ctx.report.epoch ∧ new.floor = ctx.now ∧ new.paid = 0 := by
  by_cases cleared : ctx.cachedPrice ≤ threshold ∧ ctx.now < ctx.validUntil <;>
    by_cases bad : threshold < ctx.report.price <;>
    simp only [sourceMergeClock, was, bad, cleared, and_self, true_and, ite_true, ite_false] at lost ⊢ <;>
    simp [effective] at lost ⊢ <;> omega

/-- In a report epoch a healthy stamp can first fall below that epoch only
    at the credit that starts a new auction. A rekey, transfer, prior penalty,
    queue move or ordinary tree edit cannot produce that transition. -/
theorem first_crossing {s t : Cursor} (writer : ReceiverHistory.Step s t) (valid : Valid s)
    (same : t.report.epoch = s.report.epoch) (was : effective s.clock = s.report.epoch)
    (changed : effective t.clock ≠ t.report.epoch) :
    effective t.clock + 1 = t.report.epoch ∧ t.clock.floor = t.writeTime ∧ t.clock.paid = 0 := by
  cases writer with
  | frame | request | replace | transferReceiver | transferSource | restart | penalty =>
    exact False.elim (changed was)
  | accept =>
    change s.report.epoch+1 = s.report.epoch at same
    omega
  | clear =>
    change max s.clock.observed s.report.epoch ≠ s.report.epoch at changed
    exact False.elim (changed (Nat.max_eq_right (Nat.le_trans (Nat.le_max_left _ _) valid.2)))
  | credit ctx bidId caller leaf _ report _ clock _ uniq take key =>
    have selected := detach_selected valid uniq take key
    rw [selected] at changed ⊢
    let price := (runClaim ctx bidId caller).receiver.threshold
    change effective (sourceMergeClock ctx {leaf.clock with observed := s.clock.observed} price) ≠ s.report.epoch at changed
    change effective (sourceMergeClock ctx {leaf.clock with observed := s.clock.observed} price)+1 = s.report.epoch ∧
      (sourceMergeClock ctx {leaf.clock with observed := s.clock.observed} price).floor = ctx.now ∧
      (sourceMergeClock ctx {leaf.clock with observed := s.clock.observed} price).paid = 0
    rw [clock, ← report] at changed ⊢
    exact lostStamp ctx s.clock price (report ▸ was) changed

#print axioms Writers.coherent
#print axioms claim_ids
#print axioms inventory_words
#print axioms winning
#print axioms operating_prices
#print axioms claim_clock
#print axioms report_time
#print axioms sender_batch
#print axioms standalone_read
#print axioms open_read
#print axioms fresh_start
#print axioms all_epochs
#print axioms path_bound
#print axioms healthy_clear
#print axioms first_crossing
end Inv10.CanonicalClaim
