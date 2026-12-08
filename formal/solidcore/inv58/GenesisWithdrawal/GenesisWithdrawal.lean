import OpeningReads
import GenesisRuntime

set_option autoImplicit false

namespace Inv58.GenesisWithdrawal

open OpeningReads Withdrawal
open Inv64.CanonicalRescue (TokenState writeBalance)

inductive TokenKind where
  | childRep | genesisRep | weth9
  deriving DecidableEq

def TokenKind.canonical : TokenKind → CanonicalWithdrawal.Token
  | .childRep | .genesisRep => .rep
  | .weth9 => .weth

-- Public transfer: msg.sender is the source. The credit reads the debited
-- mapping, including when both keys are identical. WETH bypasses allowance
-- because its internal transferFrom sees the same msg.sender as transfer.
def transfer (kind : TokenKind) (s : TokenState) (sender recipient : Address)
    (amount : Nat) : Option TokenState :=
  if (kind.canonical = .rep ∧ (sender = 0 ∨ recipient = 0)) ∨ s.balanceOf sender < amount then
    none
  else
    let debited := writeBalance s.balanceOf sender (s.balanceOf sender - amount)
    let credit := debited recipient + amount
    if kind.canonical = .weth ∧ maxWord < credit then none
    else
      let credited := if kind.canonical = .rep then credit % (maxWord + 1) else credit
      some { s with balanceOf := writeBalance debited recipient credited }

theorem transfer_writes {kind : TokenKind} {s out : TokenState} {sender recipient amount : Nat}
    (h : transfer kind s sender recipient amount = some out) :
    out.allowance = s.allowance ∧ out.totalSupply = s.totalSupply ∧
    (∀ a, a ≠ sender → a ≠ recipient → out.balanceOf a = s.balanceOf a) ∧
    (sender ≠ recipient → out.balanceOf sender = s.balanceOf sender - amount) ∧
    out.balanceOf recipient =
      (let credit := (if recipient = sender then s.balanceOf sender - amount
                      else s.balanceOf recipient) + amount
       if kind.canonical = .rep then credit % (maxWord + 1) else credit) := by
  unfold transfer at h
  split at h
  · contradiction
  dsimp only at h
  split at h
  · contradiction
  cases h
  refine ⟨rfl, rfl, ?_, ?_, ?_⟩
  · intro a hs hr
    simp [writeBalance, hs, hr]
  · intro distinct
    simp [writeBalance, distinct]
  · simp [writeBalance]

theorem self_transfer {kind : TokenKind} {s out : TokenState} {sender amount : Nat}
    (word : s.balanceOf sender ≤ maxWord)
    (h : transfer kind s sender sender amount = some out) :
    out.balanceOf sender = s.balanceOf sender := by
  have funded : amount ≤ s.balanceOf sender := by
    unfold transfer at h
    split at h
    · contradiction
    next guard => omega
  have bound : s.balanceOf sender < maxWord + 1 := by omega
  simpa [Nat.sub_add_cancel funded, Nat.mod_eq_of_lt bound] using (transfer_writes h).2.2.2.2

-- Amount zero is skipped by each caller; transfer itself still models the
-- public zero-amount call. Only balance storage enters this projection.
def dispatch (kind : TokenKind) (s : Accounts) (token sender recipient : Address) (amount : Nat) : Frame :=
  if amount = 0 then .ok s
  else match transfer kind ⟨s.balances token, fun _ _ => 0, 0⟩ sender recipient amount with
    | none => .error s
    | some out =>
      .ok { s with balances := fun asset => if asset = token then out.balanceOf else s.balances asset }

theorem dispatch_projection (kind : TokenKind) (s : Accounts) (token sender recipient : Address)
    (amount : Nat) :
    dispatch kind s token sender recipient amount =
      CanonicalWithdrawal.dispatch kind.canonical s token sender recipient amount := by
  have writes (account value : Nat) :
      writeBalance (s.balances token) account value =
        updateSlot s.balances token account value token := by
    funext a
    simp [writeBalance, updateSlot]
  by_cases zero : amount = 0
  · simp [dispatch, CanonicalWithdrawal.dispatch, zero]
  by_cases rejected : (kind.canonical = .rep ∧ (sender = 0 ∨ recipient = 0)) ∨
      s.balances token sender < amount
  · simp [dispatch, CanonicalWithdrawal.dispatch, transfer, CanonicalWithdrawal.transfer, zero, rejected]
  simp only [dispatch, CanonicalWithdrawal.dispatch, transfer, CanonicalWithdrawal.transfer,
    ite_eq_right zero, ite_eq_right rejected, writes]
  by_cases overflow : kind.canonical = .weth ∧
      maxWord < updateSlot s.balances token sender (s.balances token sender - amount) token recipient + amount
  · simp only [ite_eq_left overflow]
  simp only [ite_eq_right overflow]
  congr 1
  cases s
  congr 1
  funext asset a
  by_cases same : asset = token
  · subst asset
    simp [writeBalance, updateSlot]
  · simp [same, updateSlot]

def leg (e : Escrow) (oracle : Address) (kind : TokenKind) (token recipient : Address)
    (s : Accounts) : Frame :=
  if recipient = 0 then .error s else do
    let middle ← dispatch kind (debit e s token) token oracle recipient (released e (view e s) token)
    dispatch kind middle token e.account recipient (middle.balances token e.account)

private theorem send_funded {s out : Accounts} {token sender recipient amount : Address}
    (h : send s token sender recipient amount true = .ok out) :
    amount ≤ s.balances token sender := by
  unfold send at h
  split at h
  next zero => simp [zero]
  next =>
    split at h
    next ok =>
      simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
      exact ok.1.2
    next => contradiction

theorem leg_eq (e : Escrow) (oracle token recipient : Address)
    (kind : TokenKind) (s : Accounts) (outside : recipient ≠ e.account)
    (oracleNonzero : oracle ≠ 0) (escrowNonzero : e.account ≠ 0)
    (separate : oracle ≠ e.account)
    (words : ∀ owner, s.balances token owner ≤ maxWord)
    (budget : kind.canonical = .rep →
      s.balances token oracle + s.balances token e.account +
        (if recipient = oracle then 0 else s.balances token recipient) ≤ maxWord) :
    leg e oracle kind token recipient s =
      runLeg e oracle s token recipient CanonicalWithdrawal.ready := by
  by_cases dest : recipient = 0
  · simp [leg, runLeg, dest]
  let amount := released e (view e s) token
  have first := CanonicalWithdrawal.dispatch_eq_send kind.canonical (debit e s token) token oracle recipient amount
    oracleNonzero dest (words oracle) (by
      intro rep alias funded
      have bound := budget rep
      simp only [ite_eq_right alias] at bound
      change amount ≤ s.balances token oracle at funded
      change s.balances token recipient + amount ≤ maxWord
      change s.balances token oracle + s.balances token e.account +
        s.balances token recipient ≤ maxWord at bound
      omega)
  change leg e oracle kind token recipient s = runLeg e oracle s token recipient CanonicalWithdrawal.ready
  unfold leg runLeg
  simp only [dispatch_projection]
  simp only [ite_eq_right dest, CanonicalWithdrawal.ready, ite_true]
  change (do
    let middle ← CanonicalWithdrawal.dispatch kind.canonical (debit e s token) token oracle recipient amount
    CanonicalWithdrawal.dispatch kind.canonical middle token e.account recipient (middle.balances token e.account)) = _
  change _ = (match send (debit e s token) token oracle recipient amount true with
    | .error pending => Except.error pending
    | .ok middle => send middle token e.account recipient (middle.balances token e.account) true)
  rw [← first]
  have outsideEscrow : e.account ≠ recipient := Ne.symm outside
  have separateEscrow : e.account ≠ oracle := Ne.symm separate
  cases step : CanonicalWithdrawal.dispatch kind.canonical (debit e s token) token oracle recipient amount with
  | error pending => rfl
  | ok middle =>
    rw [step] at first
    have moved := send_success first.symm
    have funded : amount ≤ s.balances token oracle :=
      send_funded (s := debit e s token) first.symm
    have residual : middle.balances token e.account = s.balances token e.account := by
      simp [moved, move, debit, updateSlot, outsideEscrow, separateEscrow]
    change CanonicalWithdrawal.dispatch kind.canonical middle token e.account recipient (middle.balances token e.account) =
      send middle token e.account recipient (middle.balances token e.account) true
    apply CanonicalWithdrawal.dispatch_eq_send kind.canonical middle token e.account recipient _ escrowNonzero dest
    · rw [residual]
      exact words e.account
    · intro rep _ _
      rw [residual]
      have bound := budget rep
      change s.balances token oracle + s.balances token e.account +
        (if recipient = oracle then 0 else s.balances token recipient) ≤ maxWord at bound
      by_cases alias : recipient = oracle
      · subst recipient
        simpa [moved, move, debit, updateSlot, Nat.sub_add_cancel funded] using bound
      · simp [moved, move, debit, updateSlot, alias]
        simp [alias] at bound
        change s.balances token recipient + amount + s.balances token e.account ≤ maxWord
        omega

abbrev RepOrigin := Inv64.CanonicalRescue.Origin

def RepOrigin.kind : RepOrigin → TokenKind
  | .child _ _ => .childRep
  | .genesisStandIn _ => .genesisRep

variable {boundary : Boundary}

-- The registry may point to external genesis code. Entering this model
-- requires the exact repository runtime with its constructor word inserted.
inductive RepEvidence (s : Reads boundary) (zoltar : Address) : RepOrigin → Type where
  | child (history : Inv64.SupplyHistory.ChildCheckpoint s.balance s.supply)
      (image : String) (factory : zoltar = history.factory.address)
      (runtime : RuntimeMatch s history.factory.creationAddress image) :
      RepEvidence s zoltar (.child history.factory.key history.factory.creationAddress)
  | genesis (supply : Word) (token : Address)
      (runtime : s.runtime token = some (compiledGenesis supply.val))
      (supplyRead : s.supply token = supply.val)
      (covered : ∀ a b c, a ≠ b → c ≠ b →
        s.balance token a + s.balance token b +
          (if c = a then 0 else s.balance token c) ≤ supply.val) :
      RepEvidence s zoltar (.genesisStandIn token)

structure InstalledAt (s : Reads boundary) (receiver factory : Address) where
  oracleImage : String
  feedImplementationImage : String
  escrowImage : String
  oracleRuntime : RuntimeMatch s (s.escrow receiver).oracle oracleImage
  feedRuntime : s.runtime (s.escrow receiver).feed = some (s.feed (s.escrow receiver).feed).runtime
  feedImplementationRuntime :
    RuntimeMatch s (s.feed (s.escrow receiver).feed).implementation.val feedImplementationImage
  escrowRuntime : RuntimeMatch s receiver escrowImage
  wethRuntime : s.runtime (s.escrow receiver).collateral = some Inv59Installation.compiledWeth
  origin : RepOrigin
  repEvidence : RepEvidence s (s.factoryZoltar factory) origin
  universeBinding : (s.feed (s.escrow receiver).feed).universeId.val = origin.universeId
  registered : s.childToken (s.factoryZoltar factory) origin.universeId = some origin.token
  configured : let f := s.feed (s.escrow receiver).feed
    s.poolCollateral f.pool = f.collateral
  factoryConfigured : s.factoryOracle factory = (s.escrow receiver).oracle
  feedRegistered : let e := s.escrow receiver; let f := s.feed e.feed
    s.poolFeed factory f.pool f.universeId.val = some e.feed
  oracleBinding : (s.feed (s.escrow receiver).feed).oracle = (s.escrow receiver).oracle
  repBinding : (s.escrow receiver).rep = (s.feed (s.escrow receiver).feed).rep.val
  originBinding : (s.escrow receiver).rep = origin.token
  collateralBinding : (s.escrow receiver).collateral = (s.feed (s.escrow receiver).feed).collateral
  oracleNonzero : (s.escrow receiver).oracle ≠ 0
  collateralNonzero : (s.escrow receiver).collateral ≠ 0
  repNonzero : (s.escrow receiver).rep ≠ 0
  escrowNonzero : receiver ≠ 0
  separate : (s.escrow receiver).oracle ≠ receiver
  distinct : (s.escrow receiver).rep ≠ (s.escrow receiver).collateral
  freshForSponsor : (s.escrow receiver).sponsor ≠ receiver

variable {s : Reads boundary} {receiver factory : Address}

def oracle (s : Reads boundary) (receiver : Address) := (s.escrow receiver).oracle

-- Reuse an existing child installation and its committed SupplyHistory
-- checkpoint directly, with no change to the historical module.
def ofChild {images : RuntimeImages} (p : OpeningReads.InstalledAt s receiver factory images) :
    InstalledAt s receiver factory where
  oracleImage := images.oracle
  feedImplementationImage := images.feedImplementation
  escrowImage := images.escrow
  oracleRuntime := p.oracleRuntime
  feedRuntime := p.feedRuntime
  feedImplementationRuntime := p.feedImplementationRuntime
  escrowRuntime := p.escrowRuntime
  wethRuntime := p.wethRuntime
  origin := .child p.supplyHistory.factory.key p.supplyHistory.factory.creationAddress
  repEvidence := .child p.supplyHistory images.childRep p.zoltar (by
    have registered := p.registered
    dsimp at registered
    rw [p.zoltar, p.universeKey, p.childRegistry] at registered
    rw [Option.some.inj registered, ← p.repBinding]
    exact p.repRuntime)
  universeBinding := p.universeKey
  registered := by
    change s.childToken (s.factoryZoltar factory) p.supplyHistory.factory.key =
      some p.supplyHistory.factory.creationAddress
    rw [p.zoltar, p.childRegistry]
  configured := p.configured
  factoryConfigured := p.factoryConfigured
  feedRegistered := p.feedRegistered
  oracleBinding := p.oracleBinding
  repBinding := p.repBinding
  originBinding := by
    have registered := p.registered
    dsimp at registered
    rw [p.zoltar, p.universeKey, p.childRegistry] at registered
    exact p.repBinding.trans (Option.some.inj registered).symm
  collateralBinding := p.collateralBinding
  oracleNonzero := p.oracleNonzero
  collateralNonzero := p.collateralNonzero
  repNonzero := p.repNonzero
  escrowNonzero := p.escrowNonzero
  separate := CanonicalWithdrawal.separate p.installation
  distinct := CanonicalWithdrawal.distinct p.installation
  freshForSponsor := p.freshForSponsor

theorem genesis_requires_runtime {token : Address} (p : InstalledAt s receiver factory)
    (origin : p.origin = .genesisStandIn token) :
    ∃ supply : Word, s.runtime token = some (compiledGenesis supply.val) ∧ s.supply token = supply.val := by
  have evidence := p.repEvidence
  rw [origin] at evidence
  cases evidence with
  | genesis supply _ runtime supplyRead _ => exact ⟨supply, runtime, supplyRead⟩

private theorem repBudget (p : InstalledAt s receiver factory) (recipient : Address)
    (outside : recipient ≠ receiver) :
    s.balance p.origin.token (oracle s receiver) + s.balance p.origin.token receiver +
      (if recipient = oracle s receiver then 0 else s.balance p.origin.token recipient) ≤ maxWord := by
  have evidence := p.repEvidence
  revert evidence
  generalize p.origin = origin
  intro evidence
  cases evidence with
  | child history _ _ _ =>
    exact Nat.le_trans (Inv64.SupplyHistory.balanceBudget history _ _ p.separate _ outside).1
      (Inv64.SupplyHistory.balanceBudget history _ _ p.separate _ outside).2
  | genesis supply token _ _ covered =>
    exact Nat.le_trans (covered _ _ _ p.separate outside) (Nat.le_pred_of_lt supply.isLt)

def InstalledAt.kind (p : InstalledAt s receiver factory) (token : Address) : TokenKind :=
  if token = (s.escrow receiver).collateral then .weth9 else p.origin.kind

def InstalledAt.single (p : InstalledAt s receiver factory) (initial : Accounts)
    (caller token recipient : Address) : Frame :=
  if authorized (s.escrowAt receiver) caller token recipient then
    leg (s.escrowAt receiver) (oracle s receiver) (p.kind token) token recipient initial
  else .error initial

def InstalledAt.batch (p : InstalledAt s receiver factory) : Frame := do
  let e := s.escrowAt receiver
  let middle ← leg e (oracle s receiver) .weth9 e.collateral e.sponsor (s.accounts receiver)
  leg e (oracle s receiver) p.origin.kind e.rep e.sponsor middle

private theorem wordBalance (s : Reads boundary) (token owner : Address) :
    s.balance token owner ≤ maxWord :=
  Nat.le_pred_of_lt (s.tokenBalance token owner).isLt

private theorem wordHolder (s : Reads boundary) (receiver token : Address) :
    (s.accounts receiver).holder receiver token ≤ maxWord :=
  Nat.le_pred_of_lt (s.tokenHolder (oracle s receiver) receiver token).isLt

theorem opening_inputs (s : Reads boundary) (receiver token : Address) :
    released (s.escrowAt receiver) (view (s.escrowAt receiver) (s.accounts receiver)) token =
      s.holder (oracle s receiver) receiver token - 1 ∧
    (s.accounts receiver).balances token receiver = s.balance token receiver :=
  ⟨Nat.min_eq_right (Nat.le_trans (Nat.sub_le _ _) (wordHolder s receiver token)), rfl⟩

private theorem repWordBudget (p : InstalledAt s receiver factory) (recipient : Address)
    (outside : recipient ≠ receiver) :
    s.balance (s.escrow receiver).rep (oracle s receiver) + s.balance (s.escrow receiver).rep receiver +
      (if recipient = oracle s receiver then 0 else s.balance (s.escrow receiver).rep recipient) ≤ maxWord := by
  rw [p.originBinding]
  exact repBudget p recipient outside

theorem single_projection (p : InstalledAt s receiver factory) (caller token recipient : Address) :
    p.single (s.accounts receiver) caller token recipient = s.single receiver caller token recipient := by
  unfold InstalledAt.single Reads.single runSingle
  split
  next auth =>
    apply leg_eq _ _ _ _ _ _ auth.2.1 p.oracleNonzero p.escrowNonzero p.separate (wordBalance s token)
    intro isRep
    rcases auth.2.2 with collateral | rep
    · change token = (s.escrow receiver).collateral at collateral
      simp [InstalledAt.kind, collateral, TokenKind.canonical] at isRep
    · change token = (s.escrow receiver).rep at rep
      subst token
      exact repWordBudget p recipient auth.2.1
  next => rfl

theorem batch_projection (p : InstalledAt s receiver factory) :
    p.batch = s.batch receiver := by
  let e := s.escrowAt receiver
  have first := leg_eq e (oracle s receiver) e.collateral e.sponsor .weth9 (s.accounts receiver)
    p.freshForSponsor p.oracleNonzero p.escrowNonzero p.separate (wordBalance s _) (by
      simp [TokenKind.canonical])
  unfold InstalledAt.batch Reads.batch runBoth
  change (leg e (oracle s receiver) .weth9 e.collateral e.sponsor (s.accounts receiver) >>= _) =
    (runLeg e (oracle s receiver) (s.accounts receiver) e.collateral e.sponsor CanonicalWithdrawal.ready >>= _)
  rw [first]
  cases step : runLeg e (oracle s receiver) (s.accounts receiver) e.collateral e.sponsor
      CanonicalWithdrawal.ready with
  | error pending => rfl
  | ok middle =>
    have account := leg_accounting step p.separate p.freshForSponsor (wordHolder s receiver _)
    have frame (owner : Address) : middle.balances e.rep owner = s.balance e.rep owner :=
      account.2.2.2.2 _ _ (.inl p.distinct)
    change leg e (oracle s receiver) p.origin.kind e.rep e.sponsor middle =
      runLeg e (oracle s receiver) middle e.rep e.sponsor CanonicalWithdrawal.ready
    apply leg_eq _ _ _ _ _ _ p.freshForSponsor p.oracleNonzero p.escrowNonzero p.separate
    · intro owner
      rw [frame]
      exact wordBalance s _ _
    · intro _
      simp only [frame]
      exact repWordBudget p _ p.freshForSponsor

theorem leg_oracle_balance {e : Escrow} {oracle token recipient : Address} {initial out : Accounts}
    (separate : oracle ≠ e.account)
    (h : runLeg e oracle initial token recipient CanonicalWithdrawal.ready = .ok out) :
    out.balances token oracle =
      if recipient = oracle then initial.balances token oracle + initial.balances token e.account
      else initial.balances token oracle - released e (view e initial) token := by
  obtain ⟨_, middle, first, second⟩ := leg_success h
  have funded : released e (view e initial) token ≤ initial.balances token oracle :=
    send_funded (s := debit e initial token) first
  rw [send_success second, send_success first]
  by_cases alias : recipient = oracle
  · subst recipient
    simp [move, debit, updateSlot, separate, Ne.symm separate, Nat.sub_add_cancel funded]
  · simp [move, debit, updateSlot, alias, Ne.symm alias, separate]

theorem single_delivery (p : InstalledAt s receiver factory)
    {caller token recipient : Address} {out : Accounts}
    (h : p.single (s.accounts receiver) caller token recipient = .ok out) :
    let e := s.escrowAt receiver
    let o := oracle s receiver
    authorized e caller token recipient ∧
    (recipient ≠ e.sponsor → caller = e.sponsor) ∧
    Accounting e o (s.accounts receiver) out token recipient ∧
    out.balances token o =
      (if recipient = o then s.balance token o + s.balance token receiver
       else s.balance token o - (s.holder o receiver token - 1)) := by
  rw [single_projection] at h
  have account := single_accounting h p.separate (wordHolder s receiver token)
  have execution := h
  simp only [Reads.single, runSingle, ite_eq_left account.1] at execution
  exact ⟨account.1, account.2.1, account.2.2, by
    simpa only [(opening_inputs s receiver token).1] using! leg_oracle_balance p.separate execution⟩

theorem batch_delivery (p : InstalledAt s receiver factory) {out : Accounts}
    (h : p.batch = .ok out) :
    let e := s.escrowAt receiver
    let o := oracle s receiver
    (∀ token, token = e.collateral ∨ token = e.rep →
      out.holder receiver token = min 1 (s.holder o receiver token) ∧
      out.balances token receiver = 0 ∧
      out.balances token e.sponsor = s.balance token e.sponsor +
        ((if e.sponsor = o then 0 else s.holder o receiver token - 1) + s.balance token receiver) ∧
      out.balances token o =
        (if e.sponsor = o then s.balance token o + s.balance token receiver
         else s.balance token o - (s.holder o receiver token - 1))) ∧
    (∀ owner token, owner ≠ receiver ∨ (token ≠ e.collateral ∧ token ≠ e.rep) →
      out.holder owner token = (s.accounts receiver).holder owner token) ∧
    (∀ token owner, (token ≠ e.collateral ∧ token ≠ e.rep) ∨
      (owner ≠ o ∧ owner ≠ receiver ∧ owner ≠ e.sponsor) →
      out.balances token owner = s.balance token owner) := by
  rw [batch_projection] at h
  let e := s.escrowAt receiver
  let o := oracle s receiver
  let initial := s.accounts receiver
  change runBoth e o initial CanonicalWithdrawal.ready CanonicalWithdrawal.ready = .ok out at h
  cases first : runLeg e o initial e.collateral e.sponsor CanonicalWithdrawal.ready with
  | error pending => simp [runBoth, first, bind, Except.bind] at h
  | ok middle =>
    have second : runLeg e o middle e.rep e.sponsor CanonicalWithdrawal.ready = .ok out := by
      simpa [runBoth, first, bind, Except.bind] using h
    obtain ⟨_, _, _, cs, rs, cb, rb, cd, rd⟩ :=
      both_accounting h p.separate p.freshForSponsor p.distinct
        (wordHolder s receiver _) (wordHolder s receiver _)
    have c := leg_accounting first p.separate p.freshForSponsor (wordHolder s receiver _)
    have oldSlot := c.2.2.2.1 receiver e.rep (.inr p.distinct)
    have r := leg_accounting second p.separate p.freshForSponsor
      (oldSlot ▸ wordHolder s receiver e.rep)
    refine ⟨?_, ?_, ?_⟩
    · intro token selected
      have payment : paid e o initial token e.sponsor =
          (if e.sponsor = o then 0 else s.holder o receiver token - 1) + s.balance token receiver := by
        unfold paid
        rw [(opening_inputs s receiver token).1]
        rfl
      rcases selected with rfl | rfl
      · refine ⟨cs, cb, cd.trans (congrArg (s.balance e.collateral e.sponsor + ·) payment), ?_⟩
        change out.balances e.collateral o = _
        rw [r.2.2.2.2 e.collateral o (.inl p.distinct.symm), leg_oracle_balance p.separate first]
        exact congrArg (fun release => if e.sponsor = o then
          s.balance e.collateral o + s.balance e.collateral receiver
          else s.balance e.collateral o - release) (opening_inputs s receiver e.collateral).1
      · refine ⟨rs, rb, rd.trans (congrArg (s.balance e.rep e.sponsor + ·) payment), ?_⟩
        rw [leg_oracle_balance p.separate second]
        have balances (a : Address) : middle.balances e.rep a = initial.balances e.rep a :=
          c.2.2.2.2 _ _ (.inl p.distinct)
        have release : released e (view e middle) e.rep = s.holder o receiver e.rep - 1 := by
          change min maxWord (middle.holder receiver e.rep - 1) = _
          rw [oldSlot]
          exact (opening_inputs s receiver e.rep).1
        rw [release]
        simp only [balances]
        rfl
    · intro owner token frame
      exact (r.2.2.2.1 _ _ (frame.imp id And.right)).trans
        (c.2.2.2.1 _ _ (frame.imp id And.left))
    · intro token owner frame
      exact (r.2.2.2.2 _ _ (frame.imp And.right id)).trans
        (c.2.2.2.2 _ _ (frame.imp And.left id))

theorem single_restored (p : InstalledAt s receiver factory)
    {caller token recipient : Address} {pending : Accounts}
    (h : p.single (s.accounts receiver) caller token recipient = .error pending) :
    atomic (s.accounts receiver) (p.single (s.accounts receiver) caller token recipient) =
      s.accounts receiver := by
  rw [h]
  rfl

theorem batch_restored (p : InstalledAt s receiver factory) {pending : Accounts}
    (h : p.batch = .error pending) :
    atomic (s.accounts receiver) p.batch = s.accounts receiver := by
  rw [h]
  rfl

theorem retry_after_failure (p : InstalledAt s receiver factory) {token : Address}
    {pending out : Accounts}
    (failed : p.batch = .error pending)
    (deliverable : p.single (s.accounts receiver) (s.escrow receiver).sponsor token
      (s.escrow receiver).sponsor = .ok out) :
    ∀ caller, p.single (atomic (s.accounts receiver) p.batch) caller token
        (s.escrow receiver).sponsor = .ok out ∧
      Accounting (s.escrowAt receiver) (oracle s receiver) (s.accounts receiver) out token
        (s.escrow receiver).sponsor := by
  intro caller
  have account := single_delivery p deliverable
  have auth : authorized (s.escrowAt receiver) caller token (s.escrow receiver).sponsor :=
    ⟨.inr rfl, p.freshForSponsor, account.1.2.2⟩
  refine ⟨?_, account.2.2.1⟩
  rw [batch_restored p failed]
  simpa only [InstalledAt.single, ite_eq_left auth, ite_eq_left account.1] using deliverable

end Inv58.GenesisWithdrawal
