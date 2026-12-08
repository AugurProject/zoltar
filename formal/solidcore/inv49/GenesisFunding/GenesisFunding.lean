import CanonicalFunding
import Inv49GenesisSource

set_option autoImplicit false

namespace Inv49.GenesisFunding

open FundingHistory
open CanonicalFunding (ReporterStorage final_project mature_project amountDue approve)
open Inv64.CanonicalRescue (TokenState maxWord transferFrom writeBalance)

def spent (allowance amount : Nat) : Nat :=
  if allowance < maxWord then allowance - amount else allowance

def remainingAllowance (preserveMaximum : Bool) (allowance amount : Nat) : Nat :=
  if preserveMaximum then spent allowance amount else allowance - amount

structure Movement (before after : TokenState) (operator sender recipient amount : Nat)
    (preserveMaximum : Bool := true) : Prop where
  debit : after.balanceOf sender + amount = before.balanceOf sender
  credit : after.balanceOf recipient = before.balanceOf recipient + amount
  balances : ∀ a, a ≠ sender → a ≠ recipient → after.balanceOf a = before.balanceOf a
  allowance : after.allowance sender operator = remainingAllowance preserveMaximum (before.allowance sender operator) amount
  allowances : ∀ a b, a ≠ sender ∨ b ≠ operator → after.allowance a b = before.allowance a b
  supply : after.totalSupply = before.totalSupply

/-- Successful external observations at token checkpoints on the ordinary route. -/
structure TokenBehavior where
  preserveMaximum : Bool := true
  reads : TokenState → Nat → Prop
  moves : TokenState → Nat → Nat → Nat → Nat → TokenState → Prop
  approves : TokenState → Nat → Nat → Nat → TokenState → Prop
  readUnique : ∀ {s x y}, reads s x → reads s y → y = x
  stableMove : ∀ {s t op sender to n x y}, moves s op sender to n t →
    reads s x → reads t y → y = x
  stableApprove : ∀ {s t owner op n x y}, approves s owner op n t →
    reads s x → reads t y → y = x
  moveEffect : ∀ {s t op sender to n}, sender ≠ to → moves s op sender to n t →
    Movement s t op sender to n preserveMaximum
  approveEffect : ∀ {s t owner op n}, approves s owner op n t → t = approve s owner op n

/-- INV64's transfer model with independent spender and destination. -/
theorem deployedMove {s t : TokenState} {op sender to n : Nat}
    (distinct : sender ≠ to)
    (pair : s.balanceOf sender + s.balanceOf to ≤ s.totalSupply)
    (fits : s.totalSupply ≤ maxWord)
    (run : transferFrom s op sender to n = some t) : Movement s t op sender to n := by
  simp only [transferFrom] at run
  split at run
  · contradiction
  next guards =>
    have funds : n ≤ s.balanceOf sender := by omega
    have credit : s.balanceOf to + n < maxWord + 1 := by omega
    simp only [Option.some.injEq] at run
    subst t
    refine ⟨?_, ?_, ?_, ?_, ?_, rfl⟩
    · simp [writeBalance, distinct, Nat.sub_add_cancel funds]
    · simp [writeBalance, Ne.symm distinct, Nat.mod_eq_of_lt credit]
    · intro a ha hb
      simp [writeBalance, ha, hb]
    · simp [remainingAllowance, spent]
    · intro a b other
      rcases other with ha | hb
      · simp [ha]
      · simp [hb]

/-- Constructor allocation is the immutable getter value of this deployment. -/
def deployed (allocation : Nat) : TokenBehavior where
  reads := fun _ n => n = allocation
  moves := fun s op sender to n t =>
    s.balanceOf sender + s.balanceOf to ≤ s.totalSupply ∧
    s.totalSupply ≤ maxWord ∧ transferFrom s op sender to n = some t
  approves := fun s owner op n t => owner ≠ 0 ∧ op ≠ 0 ∧ t = approve s owner op n
  readUnique := fun x y => y.trans x.symm
  stableMove := fun _ x y => y.trans x.symm
  stableApprove := fun _ x y => y.trans x.symm
  moveEffect := fun distinct ⟨pair, fits, run⟩ => deployedMove distinct pair fits run
  approveEffect := fun ⟨_, _, eq⟩ => eq

structure Genesis where
  forkTime : Nat
  burned : Nat
  frozen : Nat

def Genesis.read (s : Genesis) (externalSupply : Nat) : Nat :=
  if s.forkTime = 0 then externalSupply - s.burned else s.frozen

def Genesis.snapshot (s : Genesis) (externalSupply time : Nat) : Genesis :=
  { s with frozen := s.read externalSupply, forkTime := time }

def Genesis.burn (s : Genesis) (amount : Nat) : Genesis :=
  if s.forkTime = 0 then { s with burned := s.burned + amount }
  else { s with frozen := s.frozen - amount }

/-- Each entry is a committed pre-fork burnRep, including its post-transfer getter. -/
inductive PreBurns (b : TokenBehavior) (zoltar : Nat) :
    TokenState → List Nat → TokenState → Prop where
  | start (s : TokenState) : PreBurns b zoltar s [] s
  | step {initial s t : TokenState} {amounts : List Nat} {sender amount externalSupply : Nat}
      (previous : PreBurns b zoltar initial amounts s)
      (positive : 0 < amount) (distinct : sender ≠ Source.burnAddress)
      (move : b.moves s zoltar sender Source.burnAddress amount t)
      (getter : b.reads t externalSupply)
      (bounded : amounts.sum + amount ≤ externalSupply ∧ externalSupply ≤ Source.maxRep) :
      PreBurns b zoltar initial (amount :: amounts) t

theorem preBurn_accounting {b : TokenBehavior} {s t : TokenState} {zoltar : Nat}
    {amounts : List Nat} (history : PreBurns b zoltar s amounts t) :
    (amounts.foldr (fun n (g : Genesis) => g.burn n) ⟨0, 0, 0⟩) = ⟨0, amounts.sum, 0⟩ := by
  induction history with
  | start => rfl
  | step _ _ _ _ _ _ ih =>
    rw [List.foldr_cons, ih]
    simp [Genesis.burn, Nat.add_comm]

theorem preBurn_token_effect {b : TokenBehavior} {s t : TokenState} {zoltar : Nat}
    {amounts : List Nat} (history : PreBurns b zoltar s amounts t) :
    t.balanceOf Source.burnAddress = s.balanceOf Source.burnAddress + amounts.sum ∧
    t.totalSupply = s.totalSupply := by
  induction history with
  | start => simp
  | step _ _ distinct move _ _ ih =>
    have effect := b.moveEffect distinct move
    rw [effect.credit, effect.supply, ih.1, ih.2]
    simp [Nat.add_comm, Nat.add_assoc]

structure Invocation where
  route : Route
  call : Call
  clocks : Clocks
  reporters : ReporterStorage
  genesis : Genesis
  registryZero : Nat
  genesisToken : Nat
  zoltar : Nat
  time : Nat
  clockAt : Nat → Nat
  thresholdDivisor : Nat
  burnDivisor : Nat
  liveInventory : Nat

def Invocation.key (i : Invocation) : Key := (i.route.ledgerAt i.call.ledger).key

structure Trace where
  before : TokenState
  funded : TokenState
  approved : TokenState
  admitted : TokenState
  sealApproved : TokenState
  final : TokenState
  reporterExternal : Nat
  fundedExternal : Nat
  nativeExternal : Nat

def reporterThreshold (i : Invocation) (tr : Trace) : Nat :=
  thresholdAt (i.genesis.read tr.reporterExternal) i.thresholdDivisor

def nativeThreshold (i : Invocation) (tr : Trace) : Nat :=
  thresholdAt (i.genesis.read tr.nativeExternal) i.thresholdDivisor

def netCredit (threshold divisor : Nat) : Nat := threshold - threshold / divisor

/-- Linked checkpoints of one successful wrapper call. Seal inventory is the live
    book after seal maturity. The live read uses the pool clock at the wall
    timestamp that the native fork records and the first seal reads back. -/
structure Committed (b : TokenBehavior) (i : Invocation) (tr : Trace) : Prop where
  authenticated : Authenticated i.route i.call.forker i.call.ledger
  zero : i.key.1 = 0
  installed : i.registryZero = i.genesisToken
  unforked : i.genesis.forkTime = 0
  timePositive : 0 < i.time
  liveClock : i.clocks.liveTick = i.clockAt i.time
  sameTick : i.clocks.sealTick = i.clocks.liveTick
  sealNoAppend : i.clocks.sealAppend = false
  thresholdDivisor : 1 < i.thresholdDivisor
  burnDivisor : Source.minBurnDivisor ≤ i.burnDivisor
  distinct : i.call.caller ≠ i.route.reporter
  payerNotBurn : i.call.caller ≠ Source.burnAddress
  reporterNotBurn : i.route.reporter ≠ Source.burnAddress
  allocated : ∀ k, i.reporters.pointer k ≤ i.reporters.lastId
  escrowPositive : 0 < (i.reporters.project.questions i.key).balance
  live : let r := (i.reporters.mature i.key.1 i.clocks.liveTick i.clocks.liveAppend).project
    (r.questions i.key).deadline = 0 ∨ r.checkpoint i.key.1 (r.questions i.key).deadline = none
  reporterRead : b.reads tr.before tr.reporterExternal
  reporterBound : i.genesis.burned ≤ tr.reporterExternal ∧ tr.reporterExternal ≤ Source.maxRep
  fund : let due := amountDue i.reporters i.key i.clocks (reporterThreshold i tr)
    if due = 0 then tr.funded = tr.before else
      b.moves tr.before i.route.reporter i.call.caller i.route.reporter due tr.funded
  fundedRead : b.reads tr.funded tr.fundedExternal
  approval : b.approves tr.funded i.route.reporter i.zoltar (reporterThreshold i tr) tr.approved
  nativeRead : b.reads tr.approved tr.nativeExternal
  nativePositive : 0 < nativeThreshold i tr
  admission : b.moves tr.approved i.zoltar i.route.reporter Source.burnAddress
    (nativeThreshold i tr) tr.admitted
  sealCovered : netCredit (nativeThreshold i tr) i.burnDivisor ≤ i.liveInventory
  sealStep : let remaining := i.liveInventory - netCredit (nativeThreshold i tr) i.burnDivisor
    if remaining = 0 then tr.sealApproved = tr.admitted ∧ tr.final = tr.admitted else
      b.approves tr.admitted i.route.reporter i.zoltar remaining tr.sealApproved ∧
      b.moves tr.sealApproved i.zoltar i.route.reporter Source.burnAddress remaining tr.final
  sealSupply : i.liveInventory - netCredit (nativeThreshold i tr) i.burnDivisor ≤
    (i.genesis.snapshot tr.nativeExternal i.time |>.burn (nativeThreshold i tr)).frozen

def forkSnapshot (i : Invocation) (tr : Trace) : Genesis :=
  i.genesis.snapshot tr.nativeExternal i.time

def admittedGenesis (i : Invocation) (tr : Trace) : Genesis :=
  (forkSnapshot i tr).burn (nativeThreshold i tr)

def admissionCredit (i : Invocation) (tr : Trace) : Nat :=
  netCredit (nativeThreshold i tr) i.burnDivisor

def childSeed (i : Invocation) (tr : Trace) : Nat :=
  (admittedGenesis i tr).frozen + admissionCredit i tr

def remaining (i : Invocation) (tr : Trace) : Nat :=
  i.liveInventory - admissionCredit i tr

def sealedGenesis (i : Invocation) (tr : Trace) : Genesis :=
  (admittedGenesis i tr).burn (remaining i tr)

def sealedCredit (i : Invocation) (tr : Trace) : Nat :=
  admissionCredit i tr + remaining i tr

def opening (i : Invocation) (tr : Trace) : Opening :=
  ⟨i.reporters.project, fun _ => i.genesis.read tr.reporterExternal,
    i.thresholdDivisor, i.burnDivisor, fun _ => tr.before.balanceOf⟩

theorem successful {b : TokenBehavior} {i : Invocation} {tr : Trace}
    (c : Committed b i tr) :
    let S := tr.reporterExternal - i.genesis.burned
    let T := thresholdAt S i.thresholdDivisor
    let H := T / i.burnDivisor
    let E := readBalance i.reporters.project i.key
    let D := T - E
    let R := i.liveInventory - (T - H)
    let payer := i.call.caller
    let reporter := i.route.reporter
    let finalReporter := (i.reporters.final i.key T i.burnDivisor i.clocks).project
    i.key.1 = 0 ∧ i.registryZero = i.genesisToken ∧
    0 < E ∧ 0 < T ∧ reporterThreshold i tr = T ∧ nativeThreshold i tr = T ∧
    (forkSnapshot i tr).forkTime = i.time ∧ (forkSnapshot i tr).frozen = S ∧
    (admittedGenesis i tr).frozen = S - T ∧
    admissionCredit i tr = T - H ∧ childSeed i tr = S - H ∧
    (sealedGenesis i tr).burned = i.genesis.burned ∧
    (∀ externalSupply, (sealedGenesis i tr).read externalSupply = S - T - R) ∧
    sealedCredit i tr = i.liveInventory ∧
    (execute i.route (opening i tr) i.call i.clocks (i.genesis.read tr.nativeExternal)).transfers =
      (if D = 0 then [] else [(payer, D)]) ∧
    tr.funded.balanceOf reporter = tr.before.balanceOf reporter + D ∧
    tr.final.balanceOf payer + D = tr.before.balanceOf payer ∧
    tr.final.balanceOf reporter + T + R = tr.before.balanceOf reporter + D ∧
    tr.final.balanceOf Source.burnAddress = tr.before.balanceOf Source.burnAddress + T + R ∧
    tr.final.totalSupply = tr.before.totalSupply ∧
    tr.final.allowance payer reporter = remainingAllowance b.preserveMaximum (tr.before.allowance payer reporter) D ∧
    tr.approved.allowance reporter i.zoltar = T ∧
    tr.admitted.allowance reporter i.zoltar = 0 ∧
    tr.sealApproved.allowance reporter i.zoltar = R ∧
    tr.final.allowance reporter i.zoltar = 0 ∧
    finalReporter.claims = i.reporters.project.claims ∧
    readBalance finalReporter i.key = max E T - H ∧
    (finalReporter.questions i.key).haircutPaid = true ∧
    (∀ other, other ≠ i.key →
      finalReporter.questions other = i.reporters.project.questions other ∧
      readBalance finalReporter other = readBalance i.reporters.project other) := by
  dsimp only
  let S := tr.reporterExternal - i.genesis.burned
  let T := thresholdAt S i.thresholdDivisor
  let E := readBalance i.reporters.project i.key
  let D := T - E
  let R := i.liveInventory - netCredit T i.burnDivisor
  have reporterRead : i.genesis.read tr.reporterExternal = S := by simp [S, Genesis.read, c.unforked]
  have reporterT : reporterThreshold i tr = T := by simp [reporterThreshold, reporterRead, T]
  have escrow : E =
      ((i.reporters.mature i.key.1 i.clocks.liveTick i.clocks.liveAppend).project.questions i.key).balance := by
    change readBalance i.reporters.project i.key = _
    rw [mature_project, ← freeze_balance i.reporters.project i.key.1 i.clocks.liveTick i.clocks.liveAppend i.key]
    have live := c.live
    dsimp only at live
    rw [mature_project] at live
    rcases live with live | live <;> simp [readBalance, visible, live]
  have due : amountDue i.reporters i.key i.clocks (reporterThreshold i tr) = D := by
    rw [reporterT]
    exact congrArg (T - ·) escrow.symm
  have fund := c.fund
  dsimp only at fund
  rw [due] at fund
  have pulled : tr.fundedExternal = tr.reporterExternal ∧
      tr.funded.balanceOf i.call.caller + D = tr.before.balanceOf i.call.caller ∧
      tr.funded.balanceOf i.route.reporter = tr.before.balanceOf i.route.reporter + D ∧
      tr.funded.balanceOf Source.burnAddress = tr.before.balanceOf Source.burnAddress ∧
      tr.funded.totalSupply = tr.before.totalSupply ∧
      tr.funded.allowance i.call.caller i.route.reporter = remainingAllowance b.preserveMaximum (tr.before.allowance i.call.caller i.route.reporter) D := by
    by_cases h : D = 0
    · have eq := ite_eq_left h ▸ fund
      have read := c.fundedRead
      rw [eq] at read
      cases b.preserveMaximum <;> simp [eq, h, remainingAllowance, spent, b.readUnique c.reporterRead read]
    · have moved := ite_eq_right h ▸ fund
      have m := b.moveEffect c.distinct moved
      exact ⟨b.stableMove moved c.reporterRead c.fundedRead, m.debit, m.credit,
        m.balances Source.burnAddress (Ne.symm c.payerNotBurn) (Ne.symm c.reporterNotBurn), m.supply, m.allowance⟩
  obtain ⟨sameExternal, payerDebit, reporterCredit, sinkFrame, supplyFrame, payerAllowance⟩ := pulled
  have sameNative := (b.stableApprove c.approval c.fundedRead c.nativeRead).trans sameExternal
  have nativeRead : i.genesis.read tr.nativeExternal = S := by rw [sameNative, reporterRead]
  have nativeT : nativeThreshold i tr = T := by simp [nativeThreshold, nativeRead, T]
  have positive : 0 < T := nativeT ▸ c.nativePositive
  have supplyBound : S ≤ Source.maxRep := Nat.le_trans (Nat.sub_le ..) c.reporterBound.2
  have thresholdBound : T ≤ S := by
    have div : S / i.thresholdDivisor ≤ S := Nat.div_le_self ..
    unfold T thresholdAt
    split
    · omega
    · have decomp := Nat.mod_add_div S i.thresholdDivisor
      have mult : S / i.thresholdDivisor ≤ i.thresholdDivisor * (S / i.thresholdDivisor) :=
        Nat.le_mul_of_pos_left _ (Nat.lt_trans (by decide : 0 < 1) c.thresholdDivisor)
      omega
  have repFits : Source.maxRep < maxWord := by decide
  have thresholdFits : T < maxWord := by omega
  have forkFrozen : (forkSnapshot i tr).frozen = S := nativeRead
  have forkTime : (forkSnapshot i tr).forkTime ≠ 0 := Nat.ne_of_gt c.timePositive
  have admittedFrozen : (admittedGenesis i tr).frozen = S - T := by
    simp [admittedGenesis, Genesis.burn, forkTime, forkFrozen, nativeT]
  have admittedTime : (admittedGenesis i tr).forkTime = i.time := by
    simp [admittedGenesis, Genesis.burn, forkSnapshot, Genesis.snapshot, Nat.ne_of_gt c.timePositive]
  have admittedBurned : (admittedGenesis i tr).burned = i.genesis.burned := by
    simp [admittedGenesis, Genesis.burn, forkSnapshot, Genesis.snapshot, Nat.ne_of_gt c.timePositive]
  have creditEq : admissionCredit i tr = netCredit T i.burnDivisor := by
    simp [admissionCredit, nativeT]
  have remainingEq : remaining i tr = R := by simp [remaining, creditEq, R]
  have remainingBound : R ≤ S - T := by
    have h : remaining i tr ≤ (admittedGenesis i tr).frozen := c.sealSupply
    rwa [remainingEq, admittedFrozen] at h
  have remainingFits : R < maxWord := by omega
  have haircutBound : T / i.burnDivisor ≤ T := Nat.div_le_self ..
  have seed : childSeed i tr = S - T / i.burnDivisor := by
    rw [childSeed, admittedFrozen, creditEq, netCredit]
    omega
  have creditCovered : netCredit T i.burnDivisor ≤ i.liveInventory := creditEq ▸ c.sealCovered
  have finalCredit : sealedCredit i tr = i.liveInventory := by
    rw [sealedCredit, creditEq, remainingEq]
    exact Nat.add_sub_of_le creditCovered
  have sealedBurned : (sealedGenesis i tr).burned = i.genesis.burned := by
    simp [sealedGenesis, Genesis.burn, admittedTime, Nat.ne_of_gt c.timePositive, admittedBurned]
  have sealedRead (x : Nat) : (sealedGenesis i tr).read x = S - T - R := by
    simp [sealedGenesis, Genesis.burn, Genesis.read, admittedTime, Nat.ne_of_gt c.timePositive,
      admittedFrozen, remainingEq]
  have approved := b.approveEffect c.approval
  rw [reporterT] at approved
  have approvedAllowance : tr.approved.allowance i.route.reporter i.zoltar = T := by simp [approved, approve]
  have admission := c.admission
  rw [nativeT] at admission
  have paid := b.moveEffect c.reporterNotBurn admission
  have admittedAllowance : tr.admitted.allowance i.route.reporter i.zoltar = 0 := by
    simp [paid.allowance, approvedAllowance, remainingAllowance, spent, thresholdFits]
  have admittedPayer : tr.admitted.balanceOf i.call.caller = tr.funded.balanceOf i.call.caller := by
    rw [paid.balances i.call.caller c.distinct c.payerNotBurn, approved]
    rfl
  have admittedPayerAllowance : tr.admitted.allowance i.call.caller i.route.reporter =
      tr.funded.allowance i.call.caller i.route.reporter := by
    rw [paid.allowances i.call.caller i.route.reporter (Or.inl c.distinct), approved]
    simp [approve, c.distinct]
  have sealStep := c.sealStep
  change (if remaining i tr = 0 then tr.sealApproved = tr.admitted ∧ tr.final = tr.admitted else
    b.approves tr.admitted i.route.reporter i.zoltar (remaining i tr) tr.sealApproved ∧
    b.moves tr.sealApproved i.zoltar i.route.reporter Source.burnAddress (remaining i tr) tr.final) at sealStep
  rw [remainingEq] at sealStep
  have sealed : tr.final.balanceOf i.call.caller = tr.admitted.balanceOf i.call.caller ∧
      tr.final.balanceOf i.route.reporter + R = tr.admitted.balanceOf i.route.reporter ∧
      tr.final.balanceOf Source.burnAddress = tr.admitted.balanceOf Source.burnAddress + R ∧
      tr.final.totalSupply = tr.admitted.totalSupply ∧
      tr.final.allowance i.call.caller i.route.reporter = tr.admitted.allowance i.call.caller i.route.reporter ∧
      tr.sealApproved.allowance i.route.reporter i.zoltar = R ∧ tr.final.allowance i.route.reporter i.zoltar = 0 := by
    by_cases h : R = 0
    · obtain ⟨sa, sf⟩ := ite_eq_left h ▸ sealStep
      simp [sa, sf, h, admittedAllowance]
    · obtain ⟨sa, sf⟩ := ite_eq_right h ▸ sealStep
      have eq := b.approveEffect sa
      have m := b.moveEffect c.reporterNotBurn sf
      refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
      · rw [m.balances i.call.caller c.distinct c.payerNotBurn, eq]
        rfl
      · simpa only [eq] using! m.debit
      · simpa only [eq] using! m.credit
      · simpa only [eq] using! m.supply
      · rw [m.allowances i.call.caller i.route.reporter (Or.inl c.distinct), eq]
        simp [approve, c.distinct]
      · simp [eq, approve]
      · simp [m.allowance, eq, approve, remainingAllowance, spent, remainingFits]
  obtain ⟨sealPayer, sealDebit, sealSink, sealTotal, sealPayerAllowance, sealAllowed, finalAllowed⟩ := sealed
  have funds : D ≤ tr.before.balanceOf i.call.caller := by omega
  have checked : Checked i.route (opening i tr) i.call i.clocks (i.genesis.read tr.nativeExternal) :=
    ⟨c.authenticated, c.distinct, Nat.lt_trans (by decide : 0 < 1) c.thresholdDivisor,
      Nat.lt_of_lt_of_le (by decide : 0 < Source.minBurnDivisor) c.burnDivisor,
      nativeRead.trans reporterRead.symm, by simpa [funding, opening, reporterRead, T] using positive,
      by simpa only [opening, funding, liveState, mature_project] using! c.live,
      c.escrowPositive, by
        change thresholdAt (i.genesis.read tr.reporterExternal) i.thresholdDivisor -
          ((freeze i.reporters.project i.key.1 i.clocks.liveTick i.clocks.liveAppend).questions i.key).balance ≤
            tr.before.balanceOf i.call.caller
        rw [reporterRead, ← mature_project, ← escrow]
        exact funds⟩
  obtain ⟨_, ePos, _, _, transfers, _, claims, balance, haircut, frame⟩ :=
    literal (FundingHistory.Committed.commit checked)
  have project : (i.reporters.final i.key T i.burnDivisor i.clocks).project =
      (execute i.route (opening i tr) i.call i.clocks (i.genesis.read tr.nativeExternal)).reporters := by
    simpa only [execute, funding, opening, reporterRead] using!
      final_project i.reporters i.key T i.burnDivisor i.clocks c.allocated
  refine ⟨c.zero, c.installed, ePos, positive, reporterT, nativeT, rfl, forkFrozen,
    admittedFrozen, creditEq, seed, sealedBurned, sealedRead, finalCredit, ?_, reporterCredit,
    ?_, ?_, ?_, ?_, ?_, approvedAllowance, admittedAllowance, sealAllowed, finalAllowed, ?_⟩
  · simpa only [opening, reporterRead] using! transfers
  · rw [sealPayer, admittedPayer]
    exact payerDebit
  · have debit : tr.admitted.balanceOf i.route.reporter + T = tr.funded.balanceOf i.route.reporter := by
      simpa only [approved] using! paid.debit
    change tr.final.balanceOf i.route.reporter + T + R = tr.before.balanceOf i.route.reporter + D
    omega
  · have burn : tr.admitted.balanceOf Source.burnAddress = tr.funded.balanceOf Source.burnAddress + T := by
      simpa only [approved] using! paid.credit
    change tr.final.balanceOf Source.burnAddress = tr.before.balanceOf Source.burnAddress + T + R
    omega
  · rw [sealTotal, paid.supply, approved]
    exact supplyFrame
  · rw [sealPayerAllowance, admittedPayerAllowance]
    exact payerAllowance
  · rw [project]
    exact ⟨claims, by simpa only [opening, reporterRead] using! balance, haircut, frame⟩

structure ReporterBook where
  storage : ReporterStorage
  liveInventory : Nat
  isSealed : Bool

structure SealState where
  token : TokenState
  genesis : Genesis
  book : ReporterBook
  migrationCredit : Nat

def firstSeal (i : Invocation) (tr : Trace) : SealState :=
  ⟨tr.final, sealedGenesis i tr,
    ⟨i.reporters.final i.key (reporterThreshold i tr) i.burnDivisor i.clocks,
      i.liveInventory, true⟩,
    sealedCredit i tr⟩

/-- State at the activation suffix's reporter call, after the coordinator's
    capital and settlement work. The frame covers the modeled state only. -/
structure ActivationFrame (i : Invocation) (tr : Trace) (before : SealState) : Prop where
  token : before.token = (firstSeal i tr).token
  genesis : before.genesis = (firstSeal i tr).genesis
  book : before.book = (firstSeal i tr).book
  migrationCredit : before.migrationCredit = (firstSeal i tr).migrationCredit

/-- Evaluate the guard and subtraction in _sealFork on the already-sealed
    branch of _sealBook. An unsealed input is outside this projection. -/
def resealRemaining (before : SealState) : Option Nat :=
  if before.book.isSealed && decide (before.migrationCredit ≤ before.book.liveInventory) then
    some (before.book.liveInventory - before.migrationCredit)
  else none

/-- Zero skips both external calls. A positive remainder executes approval
    and burn, then updates the migration credit in place. -/
def Reseal (b : TokenBehavior) (i : Invocation) (before after : SealState) : Prop :=
  match resealRemaining before with
  | none => False
  | some 0 => after = before
  | some (n + 1) =>
    let amount := n + 1
    ∃ approved : TokenState,
      b.approves before.token i.route.reporter i.zoltar amount approved ∧
      b.moves approved i.zoltar i.route.reporter Source.burnAddress amount after.token ∧
      before.genesis.forkTime ≠ 0 ∧ amount ≤ before.genesis.frozen ∧
      after.genesis = before.genesis.burn amount ∧ after.book = before.book ∧
      after.migrationCredit = before.migrationCredit + amount

/-- The wrapper's reporter reseal evaluates to zero after the first seal and
    intervening activation frame, so it preserves the entire modeled state. -/
theorem activationReseal {b : TokenBehavior} {i : Invocation} {tr : Trace}
    {before : SealState} (c : Committed b i tr) (frame : ActivationFrame i tr before) :
    resealRemaining before = some 0 ∧
    ∀ after, Reseal b i before after ↔ after = firstSeal i tr := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, credit, _⟩ := successful c
  have zero : resealRemaining before = some 0 := by
    simp [resealRemaining, frame.book, frame.migrationCredit, firstSeal, credit]
  have unchanged : before = firstSeal i tr := by
    cases before
    simp only [firstSeal, SealState.mk.injEq]
    exact ⟨frame.token, frame.genesis, frame.book, frame.migrationCredit⟩
  exact ⟨zero, fun after => by simp only [Reseal, zero]; rw [unchanged]⟩

end Inv49.GenesisFunding
