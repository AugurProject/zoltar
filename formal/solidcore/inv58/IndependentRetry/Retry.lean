import Direct
import Canonical

namespace Inv58.IndependentRetry

open Withdrawal

/-- The selected helper runs in the escrow context. Its external behavior is
    arbitrary here; its arguments identify the same escrow, asset, and recipient. -/
def route (e : Escrow) (opening : Accounts) (caller token recipient : Address)
    (helper : Address → Address → Address → Frame) : Frame :=
  if authorized e caller token recipient then helper e.account token recipient else .error opening

theorem public_rights (e : Escrow) (opening : Accounts) (token : Address)
    (outside : e.sponsor ≠ e.account) (supported : token = e.collateral ∨ token = e.rep)
    (helper : Address → Address → Address → Frame) :
    (∀ caller, route e opening caller token e.sponsor helper = helper e.account token e.sponsor) ∧
    (∀ caller recipient, caller ≠ e.sponsor → recipient ≠ e.sponsor →
      route e opening caller token recipient helper = .error opening) := by
  constructor
  · intro caller
    have auth : authorized e caller token e.sponsor := ⟨.inr rfl, outside, supported⟩
    exact ite_eq_left auth
  · intro caller recipient externalCall redirect
    exact ite_eq_right (fun auth => (auth.1.resolve_left externalCall |> redirect))

/-- Conditions for an individual ERC-20 call, including the zero-send shortcut. -/
def Payable (s : Accounts) (token sender recipient amount : Address) (accepted : Bool) : Prop :=
  amount = 0 ∨ accepted = true ∧ amount ≤ s.balances token sender ∧
    (sender = recipient ∨ s.balances token recipient + amount ≤ maxWord)

theorem payable_iff (s : Accounts) (token sender recipient amount : Address) (accepted : Bool) :
    Payable s token sender recipient amount accepted ↔
      ∃ out, send s token sender recipient amount accepted = .ok out := by
  by_cases zero : amount = 0
  · simp [Payable, send, zero]
  · simp [Payable, send, zero]
    split <;> simp_all [and_assoc]

/-- The oracle sends from its own balance. The second amount and balance checks
    read the selected token after that first call, including a send to the oracle. -/
def Available (e : Escrow) (oracle : Address) (s : Accounts) (token recipient : Address)
    (r : Response) : Prop :=
  let releasedAmount := released e (view e s) token
  let debited := debit e s token
  let middle := move debited token oracle recipient releasedAmount
  recipient ≠ 0 ∧ Payable debited token oracle recipient releasedAmount r.oracleSend ∧
    r.balanceRead = true ∧ Payable middle token e.account recipient
      (middle.balances token e.account) r.escrowSend

theorem available_iff (e : Escrow) (oracle : Address) (s : Accounts) (token recipient : Address)
    (r : Response) :
    Available e oracle s token recipient r ↔ ∃ out, runLeg e oracle s token recipient r = .ok out := by
  unfold Available
  dsimp only
  constructor
  · rintro ⟨nz, first, read, last⟩
    obtain ⟨middle, h⟩ := (payable_iff ..).mp first
    rw [← send_success h] at last
    obtain ⟨out, second⟩ := (payable_iff ..).mp last
    exact ⟨out, by simp [runLeg, nz, h, read, second]⟩
  · rintro ⟨out, done⟩
    obtain ⟨nz, middle, first, second⟩ := leg_success done
    have read : r.balanceRead = true := by
      cases h : r.balanceRead <;> simp_all [runLeg]
    refine ⟨nz, (payable_iff ..).mpr ⟨_, first⟩, read, ?_⟩
    rw [← send_success first]
    exact (payable_iff ..).mpr ⟨_, second⟩

theorem single_iff (e : Escrow) (oracle : Address) (s : Accounts)
    (caller token recipient : Address) (r : Response) :
    (∃ out, runSingle e oracle s caller token recipient r = .ok out) ↔
      authorized e caller token recipient ∧ Available e oracle s token recipient r := by
  by_cases auth : authorized e caller token recipient
  · rw [runSingle, ite_eq_left auth, and_iff_right auth, available_iff]
  · rw [runSingle, ite_eq_right auth]
    constructor
    · rintro ⟨_, impossible⟩
      contradiction
    · intro h
      exact False.elim (auth h.1)

theorem configured_eq {e : Escrow} {oracle : Address} {s : Accounts}
    (caller token recipient : Address) (r : Response)
    (o : oracle ≠ 0) (escrow : e.account ≠ 0) (separate : oracle ≠ e.account)
    (ow : s.balances e.rep oracle ≤ maxWord) (ew : s.balances e.rep e.account ≤ maxWord) :
    ConfiguredWithdrawal.withdraw e oracle s caller token recipient r =
      runSingle e oracle s caller token recipient r := by
  unfold ConfiguredWithdrawal.withdraw runSingle
  split
  next auth =>
    split
    next rep =>
      subst token
      exact ConfiguredWithdrawal.leg_projection _ _ _ _ _ o escrow auth.2.1 separate ow ew
    next => rfl
  next => rfl

/-- The previous public call can have failed on either leg of a batch or on
    an individual token. The next invocation starts from the committed state. -/
theorem retry {e : Escrow} {oracle caller token recipient : Address} {s pending : Accounts}
    {prior : Frame} {r : Response}
    (failed : prior = .error pending)
    (separate : oracle ≠ e.account) (word : s.holder e.account token ≤ maxWord)
    (auth : authorized e caller token recipient) (available : Available e oracle s token recipient r) :
    atomic s prior = s ∧ ∃ out, runSingle e oracle (atomic s prior) caller token recipient r = .ok out ∧
      (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient := by
  obtain ⟨out, run⟩ := (single_iff ..).mpr ⟨auth, available⟩
  obtain ⟨_, redirect, accounting⟩ := single_accounting run separate word
  exact ⟨by rw [failed]; rfl, out, by simpa [failed, atomic] using run, redirect, accounting⟩

theorem configured_retry {e : Escrow} {oracle token recipient : Address} {s pending : Accounts}
    {cr rr next : Response} (o : oracle ≠ 0) (escrow : e.account ≠ 0)
    (separate : oracle ≠ e.account) (word : s.holder e.account token ≤ maxWord)
    (ow : s.balances e.rep oracle ≤ maxWord) (ew : s.balances e.rep e.account ≤ maxWord)
    (failed : ConfiguredWithdrawal.batch e oracle s cr rr = .error pending)
    (available : Available e oracle s token recipient next) :
    let restored := atomic s (ConfiguredWithdrawal.batch e oracle s cr rr)
    restored = s ∧ ∀ caller, authorized e caller token recipient →
      ∃ out, ConfiguredWithdrawal.withdraw e oracle restored caller token recipient next = .ok out ∧
        (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient := by
  have rollback : atomic s (ConfiguredWithdrawal.batch e oracle s cr rr) = s := by rw [failed]; rfl
  refine ⟨rollback, ?_⟩
  intro caller auth
  obtain ⟨_, out, run, redirect, accounting⟩ := retry failed separate word auth available
  rw [rollback] at run ⊢
  exact ⟨out, by rwa [configured_eq _ _ _ _ o escrow separate ow ew], redirect, accounting⟩

theorem native_available {registry : CanonicalWithdrawal.Registry}
    {i : CanonicalWithdrawal.Installation registry} (p : CanonicalWithdrawal.Checkpoint i)
    (caller recipient : Address) (asset : CanonicalWithdrawal.Token) :
    (∃ out, CanonicalWithdrawal.single p caller asset recipient = .ok out) ↔
      authorized i.escrow caller (asset.address i) recipient ∧
      Available i.escrow i.oracle p.accounts (asset.address i) recipient CanonicalWithdrawal.ready := by
  rw [CanonicalWithdrawal.single_eq]
  exact single_iff ..

/-- The configured mainnet WETH was built with Solidity 0.4.19. Its credit
    wraps at 256 bits; both direct transfers skip the allowance branch. -/
def mainnetWeth (s : Accounts) (token sender recipient amount : Address) : Frame :=
  if amount = 0 then .ok s else
  if s.balances token sender < amount then .error s else
    let debited := updateSlot s.balances token sender (s.balances token sender - amount)
    let credit := (debited token recipient + amount) % (maxWord + 1)
    .ok {s with balances := updateSlot debited token recipient credit}

theorem weth_pays {s out : Accounts} {token sender recipient amount : Address}
    (word : s.balances token sender ≤ maxWord)
    (ready : send s token sender recipient amount true = .ok out) :
    mainnetWeth s token sender recipient amount = .ok out := by
  by_cases zero : amount = 0
  · simpa [mainnetWeth, send, zero] using ready
  have payable := (payable_iff ..).mpr ⟨_, ready⟩
  obtain ⟨_, funds, fits⟩ := payable.resolve_left zero
  rw [send_success ready]
  unfold mainnetWeth move
  simp only [zero, ite_false, Nat.not_lt_of_ge funds]
  have credit : updateSlot s.balances token sender (s.balances token sender - amount)
        token recipient + amount < maxWord + 1 := by
    rcases fits with alias | bound
    · subst recipient
      simp [updateSlot, Nat.sub_add_cancel funds]
      omega
    · by_cases alias : recipient = sender
      · subst recipient
        simp [updateSlot, Nat.sub_add_cancel funds]
        omega
      · simp [updateSlot, alias]
        omega
  rw [Nat.mod_eq_of_lt credit]

def wethLeg (e : Escrow) (oracle : Address) (s : Accounts) (recipient : Address) : Frame := do
  if recipient = 0 then .error s else
    let middle ← mainnetWeth (debit e s e.collateral) e.collateral oracle recipient
      (released e (view e s) e.collateral)
    mainnetWeth middle e.collateral e.account recipient (middle.balances e.collateral e.account)

theorem configured_weth_delivery {e : Escrow} {oracle recipient : Address} {s : Accounts}
    (outside : recipient ≠ e.account) (separate : oracle ≠ e.account)
    (word : ∀ a, s.balances e.collateral a ≤ maxWord)
    (slot : s.holder e.account e.collateral ≤ maxWord)
    (available : Available e oracle s e.collateral recipient CanonicalWithdrawal.ready) :
    ∃ out, wethLeg e oracle s recipient = .ok out ∧ Accounting e oracle s out e.collateral recipient := by
  obtain ⟨out, run⟩ := (available_iff ..).mp available
  obtain ⟨nz, middle, first, second⟩ := leg_success run
  have wordAtEscrow : middle.balances e.collateral e.account ≤ maxWord := by
    rw [send_success first]
    simpa [move, updateSlot, Ne.symm outside, Ne.symm separate, debit] using word e.account
  have oraclePaid := weth_pays (s := debit e s e.collateral) (word oracle) first
  have escrowPaid := weth_pays wordAtEscrow second
  exact ⟨out, by simp [wethLeg, nz, oraclePaid, escrowPaid, Bind.bind, Except.bind],
    leg_accounting run separate outside slot⟩

def profileSingle (e : Escrow) (oracle : Address) (s : Accounts) (caller token recipient : Address)
    (rep : Response) : Frame :=
  if authorized e caller token recipient then
    if token = e.rep then ConfiguredWithdrawal.leg e oracle s recipient rep else wethLeg e oracle s recipient
  else .error s

def profileBatch (e : Escrow) (oracle : Address) (s : Accounts) (rep : Response) : Frame := do
  let middle ← wethLeg e oracle s e.sponsor
  ConfiguredWithdrawal.leg e oracle middle e.sponsor rep

theorem weth_frame {s out : Accounts} {token sender recipient amount : Address}
    (call : mainnetWeth s token sender recipient amount = .ok out) :
    out.holder = s.holder ∧ ∀ other, other ≠ token → ∀ a, out.balances other a = s.balances other a := by
  unfold mainnetWeth at call
  split at call
  · cases call
    exact ⟨rfl, fun _ _ _ => rfl⟩
  · split at call
    · contradiction
    · cases call
      exact ⟨rfl, fun _ h _ => by simp [updateSlot, h]⟩

theorem profile_rights {e : Escrow} {oracle caller token recipient : Address} {s out : Accounts}
    {rep : Response} (o : oracle ≠ 0) (escrow : e.account ≠ 0)
    (separate : oracle ≠ e.account)
    (ow : s.balances e.rep oracle ≤ maxWord) (ew : s.balances e.rep e.account ≤ maxWord)
    (slot : s.holder e.account e.rep ≤ maxWord)
    (call : profileSingle e oracle s caller token recipient rep = .ok out) :
    authorized e caller token recipient ∧ (recipient ≠ e.sponsor → caller = e.sponsor) ∧
    ∀ other, other ≠ token → out.holder e.account other = s.holder e.account other ∧
      ∀ a, out.balances other a = s.balances other a := by
  unfold profileSingle at call
  split at call
  next auth =>
    refine ⟨auth, fun diff => auth.1.resolve_right diff, ?_⟩
    split at call
    next isRep =>
      subst token
      rw [ConfiguredWithdrawal.leg_projection _ _ _ _ _ o escrow auth.2.1 separate ow ew] at call
      have pay := leg_accounting call separate auth.2.1 slot
      intro other diff
      exact ⟨pay.2.2.2.1 _ _ (.inr diff), fun a => pay.2.2.2.2 _ a (.inl diff)⟩
    next otherToken =>
      have col := auth.2.2.resolve_right otherToken
      subst token
      unfold wethLeg at call
      split at call
      · contradiction
      · cases first : mainnetWeth (debit e s e.collateral) e.collateral oracle recipient
            (released e (view e s) e.collateral) with
        | error p => simp [first, Bind.bind, Except.bind] at call
        | ok middle =>
          simp only [first, Bind.bind, Except.bind] at call
          obtain ⟨h1, b1⟩ := weth_frame first
          obtain ⟨h2, b2⟩ := weth_frame call
          intro other diff
          refine ⟨?_, fun a => (b2 other diff a).trans (b1 other diff a)⟩
          rw [h2, h1]
          simp [debit, updateSlot, diff]
  next => contradiction

theorem profile_retry {e : Escrow} {oracle token recipient : Address} {s pending : Accounts}
    {old next : Response} (o : oracle ≠ 0) (escrow : e.account ≠ 0)
    (separate : oracle ≠ e.account)
    (words : ∀ t a, s.balances t a ≤ maxWord) (slot : s.holder e.account token ≤ maxWord)
    (failed : profileBatch e oracle s old = .error pending)
    (available : Available e oracle s token recipient (if token = e.rep then next else CanonicalWithdrawal.ready)) :
    let restored := atomic s (profileBatch e oracle s old)
    restored = s ∧ ∀ caller, authorized e caller token recipient →
      ∃ out, profileSingle e oracle restored caller token recipient next = .ok out ∧
        (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient := by
  have rollback : atomic s (profileBatch e oracle s old) = s := by rw [failed]; rfl
  refine ⟨rollback, ?_⟩
  intro caller auth
  rw [rollback]
  have redirect : recipient ≠ e.sponsor → caller = e.sponsor :=
    fun other => auth.1.resolve_right other
  by_cases rep : token = e.rep
  · subst token
    rw [ite_eq_left rfl] at available
    obtain ⟨out, run⟩ := (available_iff ..).mp available
    have eq := ConfiguredWithdrawal.leg_projection e oracle s recipient next o escrow auth.2.1 separate
      (words _ _) (words _ _)
    exact ⟨out, by simp only [profileSingle, ite_eq_left auth, ↓reduceIte, eq, run],
      redirect, leg_accounting run separate auth.2.1 slot⟩
  · rw [ite_eq_right rep] at available
    have col := auth.2.2.resolve_right rep
    subst token
    obtain ⟨out, run, pay⟩ := configured_weth_delivery auth.2.1 separate (words _) slot available
    exact ⟨out, by simp only [profileSingle, ite_eq_left auth, ite_eq_right rep, run], redirect, pay⟩

#print axioms public_rights
#print axioms profile_rights
#print axioms weth_frame
#print axioms profile_retry
#print axioms weth_pays
#print axioms configured_weth_delivery
#print axioms payable_iff
#print axioms available_iff
#print axioms single_iff
#print axioms configured_eq
#print axioms retry
#print axioms configured_retry
#print axioms native_available

end Inv58.IndependentRetry
