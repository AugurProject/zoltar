import Retry

namespace Inv58.SupportedDelivery
open Withdrawal IndependentRetry

-- Finite ownership accounting permits many rows for one holder. A balance
-- is the sum of its rows, with issuance bounded by a uint256 word.
def balance (rows : List (Address × Nat)) (owner : Address) : Nat :=
  (rows.map fun row => if row.1 = owner then row.2 else 0).sum

structure Supply (s : Accounts) (token : Address) where
  rows : List (Address × Nat)
  reads : ∀ a, s.balances token a = balance rows a
  fits : (rows.map Prod.snd).sum ≤ maxWord

private theorem three (rows : List (Address × Nat)) (a b c : Address)
    (ab : a ≠ b) (ac : a ≠ c) (bc : b ≠ c) :
    balance rows a + balance rows b + balance rows c ≤ (rows.map Prod.snd).sum := by
  induction rows with
  | nil => simp [balance]
  | cons r rs ih =>
    simp only [balance, List.map_cons, List.sum_cons] at ih ⊢
    by_cases ha : r.1 = a
    · simp [ha, ab, ac]; omega
    by_cases hb : r.1 = b
    · simp [hb, Ne.symm ab, bc]; omega
    by_cases hc : r.1 = c
    · simp [hc, Ne.symm ac, Ne.symm bc]; omega
    simp [ha, hb, hc]; omega

private theorem two (rows : List (Address × Nat)) (a b : Address) (ab : a ≠ b) :
    balance rows a + balance rows b ≤ (rows.map Prod.snd).sum := by
  induction rows with
  | nil => simp [balance]
  | cons r rs ih =>
    simp only [balance, List.map_cons, List.sum_cons] at ih ⊢
    by_cases ha : r.1 = a
    · simp [ha, ab]; omega
    by_cases hb : r.1 = b
    · simp [hb, Ne.symm ab]; omega
    simp [ha, hb]; omega

/-- Sufficient local conditions for any selected exact-transfer ERC20.
    The recipient can also be the oracle, so the first send may be a self-transfer. -/
theorem available (e : Escrow) (s : Accounts) (oracle token recipient : Address)
    (supply : Supply s token) (distinct : oracle ≠ e.account)
    (outside : recipient ≠ e.account) (recipientLive : recipient ≠ 0)
    (funded : released e (view e s) token ≤ s.balances token oracle) :
    Available e oracle s token recipient CanonicalWithdrawal.ready := by
  let amount := released e (view e s) token
  have funds : amount ≤ s.balances token oracle := funded
  have pair : s.balances token e.account + s.balances token oracle ≤ maxWord := by
    rw [supply.reads, supply.reads]
    exact Nat.le_trans (two _ _ _ (Ne.symm distinct)) supply.fits
  unfold Available
  dsimp only
  refine ⟨recipientLive, Or.inr ⟨rfl, funded, ?_⟩, rfl, Or.inr ⟨rfl, Nat.le_refl _, Or.inr ?_⟩⟩
  · by_cases alias : recipient = oracle
    · exact Or.inl alias.symm
    · apply Or.inr
      have total : s.balances token recipient + s.balances token oracle ≤ maxWord := by
        rw [supply.reads, supply.reads]
        exact Nat.le_trans (two _ _ _ alias) supply.fits
      change s.balances token recipient + amount ≤ maxWord
      omega
  · by_cases alias : recipient = oracle
    · subst recipient
      simp only [move, debit, updateSlot, and_self, true_and, ite_true,
        Ne.symm distinct, ite_false, Nat.sub_add_cancel funded]
      omega
    · have total : s.balances token recipient + s.balances token e.account + s.balances token oracle ≤ maxWord := by
        rw [supply.reads, supply.reads, supply.reads]
        exact Nat.le_trans (three _ _ _ _ outside alias (Ne.symm distinct)) supply.fits
      simp only [move, debit, updateSlot, and_self, true_and, ite_true,
        alias, Ne.symm outside, Ne.symm distinct, ite_false]
      change s.balances token recipient + amount + s.balances token e.account ≤ maxWord
      omega

/-- A released funded credit plus escrow residual is independently deliverable by any
    caller to the sponsor. Successful redirects require the sponsor as caller. -/
theorem delivery {e : Escrow} {s : Accounts} {oracle token recipient : Address}
    (supported : token = e.collateral ∨ token = e.rep) (supply : Supply s token)
    (distinct : oracle ≠ e.account) (outside : recipient ≠ e.account) (nz : recipient ≠ 0)
    (word : s.holder e.account token ≤ maxWord)
    (funded : released e (view e s) token ≤ s.balances token oracle) (caller : Address) :
    ((∃ out, runSingle e oracle s caller token recipient CanonicalWithdrawal.ready = .ok out) ↔
      caller = e.sponsor ∨ recipient = e.sponsor) ∧
    (∀ out, runSingle e oracle s caller token recipient CanonicalWithdrawal.ready = .ok out →
      Accounting e oracle s out token recipient) := by
  refine ⟨?_, fun _ run => (single_accounting run distinct word).2.2⟩
  rw [single_iff]
  exact ⟨fun h => h.1.1, fun h => ⟨⟨h, outside, supported⟩,
    available e s _ _ _ supply distinct outside nz funded⟩⟩

/-- Failure of either leg rolls the whole call back. A separately submitted
    selected leg requires no assumptions about the idle token's transfer behavior. -/
theorem retry_selected {e : Escrow} {s : Accounts} {oracle token other recipient : Address}
    {prior : Frame} (failed : ∃ pending, prior = .error pending)
    (supported : token = e.collateral ∨ token = e.rep) (different : other ≠ token)
    (supply : Supply s token) (distinct : oracle ≠ e.account)
    (outside : recipient ≠ e.account) (nz : recipient ≠ 0)
    (word : s.holder e.account token ≤ maxWord)
    (funded : released e (view e s) token ≤ s.balances token oracle)
    (caller : Address) (permitted : caller = e.sponsor ∨ recipient = e.sponsor) :
    let restored := atomic s prior
    restored = s ∧ ∃ out, runSingle e oracle restored caller token recipient CanonicalWithdrawal.ready = .ok out ∧
      (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient ∧
      out.holder e.account other = s.holder e.account other ∧
      (∀ a, out.balances other a = s.balances other a) := by
  obtain ⟨_, rfl⟩ := failed
  obtain ⟨perm, acc⟩ := delivery supported supply distinct outside nz word funded caller
  obtain ⟨out, success⟩ := perm.mpr permitted
  have h := acc out success
  exact ⟨rfl, out, success, fun d => permitted.resolve_right d, h,
    h.2.2.2.1 e.account other (.inr different), fun a => h.2.2.2.2 other a (.inl different)⟩

end Inv58.SupportedDelivery
