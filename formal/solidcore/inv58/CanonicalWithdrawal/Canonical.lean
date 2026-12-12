import Accounting

set_option autoImplicit false

namespace Inv58.CanonicalWithdrawal
open Withdrawal

inductive Code where
  | oracle | feed | escrow | childRep | weth9
  deriving DecidableEq

structure Registry where
  code : Address → Option Code
  childToken : Address → Nat → Option Address
  collateral : Address → Address
  factoryZoltar : Address → Address
  cloneBindings : Address → Nat × Address
  factoryOracle : Address → Address
  poolFeed : Address → Address → Nat → Option Address

-- The feed and escrow bindings are observations of the installed contracts.
-- The feed's universe and REP address are read together from its clone suffix.
structure Installation (r : Registry) where
  zoltar : Address
  factory : Address
  pool : Address
  universeId : Nat
  oracle : Address
  feed : Address
  escrow : Escrow
  feedOracle : Address
  feedCollateral : Address
  feedRep : Address
  escrowOracle : Address
  escrowFeed : Address
  oracleCode : r.code oracle = some .oracle
  feedCode : r.code feed = some .feed
  escrowCode : r.code escrow.account = some .escrow
  repCode : r.code escrow.rep = some .childRep
  wethCode : r.code escrow.collateral = some .weth9
  child : universeId ≠ 0
  registered : r.childToken zoltar universeId = some feedRep
  configured : r.collateral pool = feedCollateral
  zoltarBinding : r.factoryZoltar factory = zoltar
  cloneBinding : r.cloneBindings feed = (universeId, feedRep)
  factoryConfigured : r.factoryOracle factory = oracle
  feedRegistered : r.poolFeed factory pool universeId = some feed
  feedOracleBinding : feedOracle = oracle
  escrowOracleBinding : escrowOracle = feedOracle
  escrowFeedBinding : escrowFeed = feed
  escrowRepBinding : escrow.rep = feedRep
  escrowCollateralBinding : escrow.collateral = feedCollateral
  oracleNonzero : oracle ≠ 0
  collateralNonzero : escrow.collateral ≠ 0
  repNonzero : escrow.rep ≠ 0
  escrowNonzero : escrow.account ≠ 0
  freshForSponsor : escrow.sponsor ≠ escrow.account

theorem separate {r : Registry} (i : Installation r) : i.oracle ≠ i.escrow.account := by
  intro alias
  have installed := i.oracleCode
  rw [alias, i.escrowCode] at installed
  contradiction

theorem distinct {r : Registry} (i : Installation r) : i.escrow.rep ≠ i.escrow.collateral := by
  intro alias
  have installed := i.repCode
  rw [alias, i.wethCode] at installed
  contradiction

structure Checkpoint {r : Registry} (i : Installation r) where
  holder : Address → Address → Address → Nat
  balances : Address → Address → Nat
  holderWord : ∀ token, holder i.oracle i.escrow.account token ≤ maxWord
  balanceWord : ∀ token owner, balances token owner ≤ maxWord
  repBudget : ∀ recipient, recipient ≠ i.escrow.account →
    balances i.escrow.rep i.oracle + balances i.escrow.rep i.escrow.account +
      (if recipient = i.oracle then 0 else balances i.escrow.rep recipient) ≤ maxWord

def Checkpoint.accounts {r : Registry} {i : Installation r} (p : Checkpoint i) : Accounts :=
  ⟨p.holder i.oracle, p.balances⟩

inductive Token where
  | rep | weth
  deriving DecidableEq

def Token.address {r : Registry} (i : Installation r) : Token → Address
  | .rep => i.escrow.rep
  | .weth => i.escrow.collateral

def Token.other : Token → Token
  | .rep => .weth
  | .weth => .rep

theorem other_distinct {r : Registry} (i : Installation r) (t : Token) :
    t.other.address i ≠ t.address i := by
  cases t
  · exact Ne.symm (distinct i)
  · exact distinct i

-- REP reaches the ordinary _update branch. WETH's internal transferFrom
-- keeps src = msg.sender and skips the allowance branch.
def transfer (t : Token) (s : Accounts) (token sender recipient : Address) (amount : Nat) : Frame :=
  if (t = .rep ∧ (sender = 0 ∨ recipient = 0)) ∨ s.balances token sender < amount then
    .error s
  else
    let debited := updateSlot s.balances token sender (s.balances token sender - amount)
    let credit := debited token recipient + amount
    if t = .weth ∧ maxWord < credit then .error s
    else
      let credited := updateSlot debited token recipient
        (if t = .rep then credit % (maxWord + 1) else credit)
      .ok { s with balances := credited }

def dispatch (t : Token) (s : Accounts) (token sender recipient : Address) (amount : Nat) : Frame :=
  if amount = 0 then .ok s else transfer t s token sender recipient amount

theorem dispatch_eq_send (t : Token) (s : Accounts) (token sender recipient : Address)
    (amount : Nat) (senderNonzero : sender ≠ 0) (recipientNonzero : recipient ≠ 0)
    (sourceWord : s.balances token sender ≤ maxWord)
    (repCredit : t = .rep → recipient ≠ sender → amount ≤ s.balances token sender →
      s.balances token recipient + amount ≤ maxWord) :
    dispatch t s token sender recipient amount = send s token sender recipient amount true := by
  by_cases zero : amount = 0
  · simp [dispatch, send, zero]
  by_cases funded : amount ≤ s.balances token sender
  · by_cases alias : recipient = sender
    · subst recipient
      cases t <;> simp [dispatch, transfer, send, move, zero, senderNonzero, funded,
        Nat.not_lt.mpr funded, updateSlot, Nat.sub_add_cancel funded,
        Nat.mod_eq_of_lt (by omega : s.balances token sender < maxWord + 1),
        Nat.not_lt.mpr sourceWord]
    · cases t
      · have fits := repCredit rfl alias funded
        simp [dispatch, transfer, send, move, zero, senderNonzero, recipientNonzero, funded,
          Nat.not_lt.mpr funded, updateSlot, alias, Ne.symm alias, fits,
          Nat.mod_eq_of_lt (by omega : s.balances token recipient + amount < maxWord + 1)]
      · by_cases fits : s.balances token recipient + amount ≤ maxWord
        · simp [dispatch, transfer, send, move, zero, funded, Nat.not_lt.mpr funded,
            updateSlot, alias, Ne.symm alias, fits, Nat.not_lt.mpr fits]
        · simp [dispatch, transfer, send, zero, funded, Nat.not_lt.mpr funded,
            updateSlot, alias, Ne.symm alias, fits, Nat.lt_of_not_ge fits]
  · simp [dispatch, transfer, send, zero, funded, Nat.lt_of_not_ge funded]

def canonicalLeg (e : Escrow) (oracle : Address) (t : Token) (token recipient : Address)
    (s : Accounts) : Frame :=
  if recipient = 0 then .error s else do
    let middle ← dispatch t (debit e s token) token oracle recipient (released e (view e s) token)
    dispatch t middle token e.account recipient (middle.balances token e.account)

def ready : Response := ⟨true, true, true⟩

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

theorem leg_eq {r : Registry} (i : Installation r) (t : Token)
    (s : Accounts) (recipient : Address) (outside : recipient ≠ i.escrow.account)
    (words : ∀ owner, s.balances (t.address i) owner ≤ maxWord)
    (budget : t = .rep →
      s.balances (t.address i) i.oracle + s.balances (t.address i) i.escrow.account +
        (if recipient = i.oracle then 0 else s.balances (t.address i) recipient) ≤ maxWord) :
    canonicalLeg i.escrow i.oracle t (t.address i) recipient s =
      runLeg i.escrow i.oracle s (t.address i) recipient ready := by
  by_cases dest : recipient = 0
  · simp [canonicalLeg, runLeg, dest]
  let e := i.escrow
  let token := t.address i
  let amount := released e (view e s) token
  have first := dispatch_eq_send t (debit e s token) token i.oracle recipient amount
    i.oracleNonzero dest (words i.oracle) (by
      intro rep alias funded
      have bound := budget rep
      simp only [ite_eq_right alias] at bound
      change amount ≤ s.balances token i.oracle at funded
      change s.balances token recipient + amount ≤ maxWord
      change s.balances token i.oracle + s.balances token e.account +
        s.balances token recipient ≤ maxWord at bound
      omega)
  change canonicalLeg e i.oracle t token recipient s = runLeg e i.oracle s token recipient ready
  unfold canonicalLeg runLeg
  simp only [ite_eq_right dest, ready, ite_true]
  change (do
    let middle ← dispatch t (debit e s token) token i.oracle recipient amount
    dispatch t middle token e.account recipient (middle.balances token e.account)) = _
  change _ = (match send (debit e s token) token i.oracle recipient amount true with
    | .error pending => Except.error pending
    | .ok middle => send middle token e.account recipient (middle.balances token e.account) true)
  rw [← first]
  have outsideEscrow : e.account ≠ recipient := Ne.symm outside
  have separateEscrow : e.account ≠ i.oracle := Ne.symm (separate i)
  cases step : dispatch t (debit e s token) token i.oracle recipient amount with
  | error pending => rfl
  | ok middle =>
    rw [step] at first
    have moved := send_success first.symm
    have funded : amount ≤ s.balances token i.oracle :=
      send_funded (s := debit e s token) first.symm
    have residual : middle.balances token e.account = s.balances token e.account := by
      simp [moved, move, debit, updateSlot, outsideEscrow, separateEscrow]
    change dispatch t middle token e.account recipient (middle.balances token e.account) =
      send middle token e.account recipient (middle.balances token e.account) true
    apply dispatch_eq_send t middle token e.account recipient _ i.escrowNonzero dest
    · rw [residual]
      exact words e.account
    · intro rep _ _
      rw [residual]
      have bound := budget rep
      change s.balances token i.oracle + s.balances token e.account +
        (if recipient = i.oracle then 0 else s.balances token recipient) ≤ maxWord at bound
      by_cases alias : recipient = i.oracle
      · subst recipient
        simpa [moved, move, debit, updateSlot, Nat.sub_add_cancel funded] using bound
      · simp [moved, move, debit, updateSlot, alias]
        simp [alias] at bound
        change s.balances token recipient + amount + s.balances token e.account ≤ maxWord
        omega

theorem opening_leg_eq {r : Registry} {i : Installation r} (p : Checkpoint i)
    (t : Token) (recipient : Address) (outside : recipient ≠ i.escrow.account) :
    canonicalLeg i.escrow i.oracle t (t.address i) recipient p.accounts =
      runLeg i.escrow i.oracle p.accounts (t.address i) recipient ready := by
  apply leg_eq i t p.accounts recipient outside (p.balanceWord _)
  intro rep
  subst t
  exact p.repBudget recipient outside

def single {r : Registry} {i : Installation r} (p : Checkpoint i)
    (caller : Address) (t : Token) (recipient : Address) : Frame :=
  if authorized i.escrow caller (t.address i) recipient then
    canonicalLeg i.escrow i.oracle t (t.address i) recipient p.accounts
  else .error p.accounts

theorem single_eq {r : Registry} {i : Installation r} (p : Checkpoint i)
    (caller : Address) (t : Token) (recipient : Address) :
    single p caller t recipient =
      runSingle i.escrow i.oracle p.accounts caller (t.address i) recipient ready := by
  unfold single runSingle
  split
  next auth => exact opening_leg_eq p t recipient auth.2.1
  next => rfl

theorem single_success {r : Registry} {i : Installation r} {p : Checkpoint i}
    {caller recipient : Address} {t : Token} {out : Accounts}
    (h : single p caller t recipient = .ok out) :
    authorized i.escrow caller (t.address i) recipient ∧
    (recipient ≠ i.escrow.sponsor → caller = i.escrow.sponsor) ∧
    Accounting i.escrow i.oracle p.accounts out (t.address i) recipient ∧
    out.balances (t.address i) i.oracle =
      (if recipient = i.oracle then p.balances (t.address i) i.oracle + p.balances (t.address i) i.escrow.account
       else p.balances (t.address i) i.oracle - released i.escrow (view i.escrow p.accounts) (t.address i)) ∧
    out.holder i.escrow.account (t.other.address i) = p.holder i.oracle i.escrow.account (t.other.address i) ∧
    (∀ owner, out.balances (t.other.address i) owner = p.balances (t.other.address i) owner) := by
  rw [single_eq] at h
  obtain ⟨auth, redirect, accounting⟩ := single_accounting h (separate i) (p.holderWord _)
  have leg := h
  simp only [runSingle, ite_eq_left auth] at leg
  obtain ⟨_, middle, first, second⟩ := leg_success leg
  have funded : released i.escrow (view i.escrow p.accounts) (t.address i) ≤
      p.balances (t.address i) i.oracle := send_funded first
  refine ⟨auth, redirect, accounting, ?_, accounting.2.2.2.1 _ _ (.inr (other_distinct i t)),
    fun owner => accounting.2.2.2.2 _ owner (.inl (other_distinct i t))⟩
  rw [send_success second, send_success first]
  by_cases alias : recipient = i.oracle
  · subst recipient
    simp [move, debit, updateSlot, separate i, Ne.symm (separate i), Checkpoint.accounts]
    exact Nat.sub_add_cancel funded
  · simp [move, debit, updateSlot, alias, Ne.symm alias, separate i, Checkpoint.accounts]

theorem single_rollback {r : Registry} {i : Installation r} {p : Checkpoint i}
    {caller recipient : Address} {t : Token} {pending : Accounts}
    (h : single p caller t recipient = .error pending) :
    atomic p.accounts (single p caller t recipient) = p.accounts := by
  by_cases auth : authorized i.escrow caller (t.address i) recipient
  · rw [single_eq]
    simp only [single, ite_eq_left auth, opening_leg_eq p t recipient auth.2.1] at h
    exact Withdrawal.single_rollback h
  · simp [single, auth, atomic]

def batch {r : Registry} {i : Installation r} (p : Checkpoint i) : Frame := do
  let middle ← canonicalLeg i.escrow i.oracle .weth i.escrow.collateral i.escrow.sponsor p.accounts
  canonicalLeg i.escrow i.oracle .rep i.escrow.rep i.escrow.sponsor middle

theorem batch_eq {r : Registry} {i : Installation r} (p : Checkpoint i) :
    batch p = runBoth i.escrow i.oracle p.accounts ready ready := by
  have weth := opening_leg_eq p .weth i.escrow.sponsor i.freshForSponsor
  change canonicalLeg i.escrow i.oracle .weth i.escrow.collateral i.escrow.sponsor p.accounts =
    runLeg i.escrow i.oracle p.accounts i.escrow.collateral i.escrow.sponsor ready at weth
  unfold batch runBoth
  rw [weth]
  cases step : runLeg i.escrow i.oracle p.accounts i.escrow.collateral i.escrow.sponsor ready with
  | error pending => rfl
  | ok middle =>
    have account := leg_accounting step (separate i) i.freshForSponsor (p.holderWord _)
    have repBalance : ∀ owner, middle.balances i.escrow.rep owner = p.balances i.escrow.rep owner :=
      fun owner => account.2.2.2.2 _ owner (.inl (distinct i))
    apply leg_eq i .rep middle i.escrow.sponsor i.freshForSponsor
    · intro owner
      rw [show Token.address i .rep = i.escrow.rep from rfl, repBalance]
      exact p.balanceWord _ _
    · intro _
      simpa only [Token.address, repBalance] using p.repBudget i.escrow.sponsor i.freshForSponsor

theorem batch_rollback {r : Registry} {i : Installation r} {p : Checkpoint i}
    {pending : Accounts} (h : batch p = .error pending) :
    atomic p.accounts (batch p) = p.accounts := by
  rw [batch_eq] at h ⊢
  cases step : runLeg i.escrow i.oracle p.accounts i.escrow.collateral i.escrow.sponsor ready with
  | error failed =>
    have equal : failed = pending := by simpa [runBoth, step, bind, Except.bind] using h
    subst failed
    exact Withdrawal.batch_rollback (middle := p.accounts) (.inl step)
  | ok middle =>
    exact Withdrawal.batch_rollback (.inr ⟨step, by simpa [runBoth, step, bind, Except.bind] using h⟩)

theorem batch_success {r : Registry} {i : Installation r} {p : Checkpoint i}
    {out : Accounts} (h : batch p = .ok out) :
    ∀ t : Token,
      out.holder i.escrow.account (t.address i) = min 1 (p.holder i.oracle i.escrow.account (t.address i)) ∧
      out.balances (t.address i) i.escrow.account = 0 ∧
      out.balances (t.address i) i.escrow.sponsor =
        p.balances (t.address i) i.escrow.sponsor + paid i.escrow i.oracle p.accounts (t.address i) i.escrow.sponsor := by
  rw [batch_eq] at h
  obtain ⟨_, _, _, wethSlot, repSlot, wethEscrow, repEscrow, wethSponsor, repSponsor⟩ :=
    both_accounting h (separate i) i.freshForSponsor (distinct i) (p.holderWord _) (p.holderWord _)
  intro t
  cases t
  · exact ⟨repSlot, repEscrow, repSponsor⟩
  · exact ⟨wethSlot, wethEscrow, wethSponsor⟩

theorem independent_after_rollback {r : Registry} {i : Installation r} {p : Checkpoint i}
    {t : Token} {pending out : Accounts} (failed : batch p = .error pending)
    (deliverable : single p i.escrow.sponsor t i.escrow.sponsor = .ok out) :
    atomic p.accounts (batch p) = p.accounts ∧
    (∀ caller, single p caller t i.escrow.sponsor = .ok out) ∧
    out.holder i.escrow.account (t.other.address i) = p.holder i.oracle i.escrow.account (t.other.address i) ∧
    (∀ owner, out.balances (t.other.address i) owner = p.balances (t.other.address i) owner) := by
  have supported : t.address i = i.escrow.collateral ∨ t.address i = i.escrow.rep := by
    cases t
    · exact .inr rfl
    · exact .inl rfl
  have auth (caller : Address) : authorized i.escrow caller (t.address i) i.escrow.sponsor :=
    ⟨.inr rfl, i.freshForSponsor, supported⟩
  have account := single_success deliverable
  refine ⟨batch_rollback failed, ?_, account.2.2.2.2⟩
  intro caller
  simpa only [single, ite_eq_left (auth caller), ite_eq_left (auth i.escrow.sponsor)] using deliverable

private def registry : Registry where
  code address := match address with
    | 1 => some .escrow
    | 3 => some .weth9
    | 4 => some .childRep
    | 8 => some .feed
    | 9 => some .oracle
    | _ => none
  childToken z u := if z = 5 ∧ u = 1 then some 4 else none
  collateral pool := if pool = 6 then 3 else 0
  factoryZoltar factory := if factory = 10 then 5 else 0
  cloneBindings feed := if feed = 8 then (1, 4) else (0, 0)
  factoryOracle factory := if factory = 10 then 9 else 0
  poolFeed f pool u := if f = 10 ∧ pool = 6 ∧ u = 1 then some 8 else none

private def installed : Installation registry where
  zoltar := 5
  factory := 10
  pool := 6
  universeId := 1
  oracle := 9
  feed := 8
  escrow := ⟨1, 2, 3, 4⟩
  feedOracle := 9
  feedCollateral := 3
  feedRep := 4
  escrowOracle := 9
  escrowFeed := 8
  oracleCode := rfl
  feedCode := rfl
  escrowCode := rfl
  repCode := rfl
  wethCode := rfl
  child := by decide
  registered := rfl
  configured := rfl
  zoltarBinding := rfl
  cloneBinding := rfl
  factoryConfigured := rfl
  feedRegistered := rfl
  feedOracleBinding := rfl
  escrowOracleBinding := rfl
  escrowFeedBinding := rfl
  escrowRepBinding := rfl
  escrowCollateralBinding := rfl
  oracleNonzero := by decide
  collateralNonzero := by decide
  repNonzero := by decide
  escrowNonzero := by decide
  freshForSponsor := by decide

-- Keep the registry and selected addresses fixed while changing a single
-- observation. Both discrepancies exclude the corresponding installation.
example (i : Installation { registry with factoryZoltar := fun _ => 99 })
    (selected : i.zoltar = 5) : False := by
  have mismatch : 99 = 5 := i.zoltarBinding.trans selected
  contradiction

example (i : Installation { registry with cloneBindings := fun _ => (2, 4) })
    (selected : i.universeId = 1) : False := by
  have mismatch : 2 = 1 := (congrArg Prod.fst i.cloneBinding).trans selected
  contradiction

example (i : Installation { registry with cloneBindings := fun _ => (1, 99) })
    (factory : i.zoltar = 5) (selectedUniverse : i.universeId = 1) : False := by
  have registered : registry.childToken i.zoltar i.universeId = some i.feedRep := i.registered
  rw [factory, selectedUniverse] at registered
  have token : (4 : Address) = i.feedRep := Option.some.inj registered
  have observed : (99 : Address) = i.feedRep := congrArg Prod.snd i.cloneBinding
  have mismatch : (99 : Address) = 4 := observed.trans token.symm
  contradiction

private def exampleBalances (repFunded : Bool) (token owner : Address) : Nat :=
  if owner = 1 then 4
  else if owner = 9 then (if token = 4 ∧ repFunded = false then 5 else 100)
  else if owner = 2 ∨ owner = 7 then 13 else 0

private theorem example_balance_bound (funded : Bool) (token owner : Address) :
    exampleBalances funded token owner ≤ 100 := by
  unfold exampleBalances
  repeat' first | split | decide

private def opening (repFunded : Bool) : Checkpoint installed where
  holder _ owner token := if owner = 1 then (if token = 4 then 11 else 6) else 0
  balances := exampleBalances repFunded
  holderWord := fun token => by
    change (if token = 4 then 11 else 6) ≤ maxWord
    split <;> decide
  balanceWord := fun token owner => Nat.le_trans (example_balance_bound repFunded token owner) (by decide)
  repBudget := fun recipient _ => by
    change exampleBalances repFunded 4 9 + exampleBalances repFunded 4 1 +
      (if recipient = 9 then 0 else exampleBalances repFunded 4 recipient) ≤ maxWord
    have o := example_balance_bound repFunded 4 9
    have e := example_balance_bound repFunded 4 1
    have d := example_balance_bound repFunded 4 recipient
    have w : 300 ≤ maxWord := by decide
    split <;> omega

-- Sponsor redirects REP. The WETH claim and balance map survive intact.
example :
    match single (opening true) 2 .rep 7 with
    | .error _ => False
    | .ok out => out.holder 1 4 = 1 ∧ out.balances 4 1 = 0 ∧ out.balances 4 9 = 90 ∧
      out.balances 4 7 = 27 ∧ out.holder 1 3 = 6 ∧ out.balances 3 1 = 4 := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

-- A redirect to the oracle makes the first transfer a self-transfer.
example :
    match single (opening true) 2 .weth 9 with
    | .error _ => False
    | .ok out => out.balances 3 9 = 104 ∧ out.balances 3 1 = 0 ∧ out.holder 1 4 = 11 := by
  exact ⟨rfl, rfl, rfl⟩

example :
    match batch (opening true) with
    | .error _ => False
    | .ok out => out.balances 3 2 = 22 ∧ out.balances 4 2 = 27 := by
  exact ⟨rfl, rfl⟩

-- Insufficient REP at the oracle aborts the batch after WETH. Any caller
-- can then deliver WETH to the sponsor from the restored opening state.
example :
    (match batch (opening false) with
    | .ok _ => False
    | .error pending => pending.balances 3 2 = 22 ∧ pending.holder 1 4 = 1) ∧
    atomic (opening false).accounts (batch (opening false)) = (opening false).accounts ∧
    (match single (opening false) 17 .weth 2 with
    | .error _ => False
    | .ok out => out.balances 3 2 = 22 ∧ out.holder 1 4 = 11 ∧ out.balances 4 1 = 4) := by
  exact ⟨⟨rfl, rfl⟩, rfl, ⟨rfl, rfl, rfl⟩⟩

#print axioms dispatch_eq_send
#print axioms leg_eq
#print axioms single_success
#print axioms single_rollback
#print axioms batch_success
#print axioms batch_rollback
#print axioms independent_after_rollback

end Inv58.CanonicalWithdrawal
