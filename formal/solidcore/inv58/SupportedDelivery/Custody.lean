import Delivery

namespace Inv58.SupportedDelivery
open Withdrawal

/-- Per ERC20, aggregate withdrawable holder amounts, open game stakes and
    actual oracle custody. Holder sentinels never contribute to free claims. -/
structure Reserve where
  free : Nat
  stake : Nat
  cash : Nat

def Reserve.covered (s : Reserve) := s.free + s.stake ≤ s.cash

-- Report and dispute funding can consume internal credit, with the balance
-- pulled externally. Here 'taken' is the gross charge before that split.
structure Change where
  old : Nat
  next : Nat
  taken : Nat
  credited : Nat

inductive Game : Change → Prop where
  | report (amount : Nat) : Game ⟨0, amount, amount, 0⟩
  | settle (amount : Nat) : Game ⟨amount, 0, 0, amount⟩
  -- Same formula for the non-swapped side of either dispute direction.
  | difference (old next : Nat) : Game ⟨old, next, next-old, old-next⟩
  -- The swapped side pays the protocol fee only if a recipient exists.
  -- A self-dispute charges or credits the net change. The token-1
  -- subtraction is guarded by successful checked arithmetic.
  | self (old next protocol paidProtocol : Nat) (fits : paidProtocol ≤ protocol) :
      Game ⟨old, next, next+protocol-old, old-(next+protocol)+paidProtocol⟩
  | replace (old next fee protocol paidProtocol : Nat) (fits : paidProtocol ≤ protocol) :
      Game ⟨old, next, next+old+fee+protocol, 2*old+fee+paidProtocol⟩

theorem Game.financed (g : Game c) : c.next+c.credited ≤ c.old+c.taken := by
  cases g <;> dsimp only <;> omega

inductive History : Reserve → Prop where
  | deploy : History ⟨0,0,0⟩
  | donated (s : Reserve) (n : Nat) : History s → History {s with cash := s.cash+n}
  -- External ERC20 direct or Permit2 deposit.
  | deposit (s : Reserve) (n : Nat) : History s → History ⟨s.free+n,s.stake,s.cash+n⟩
  -- Includes a successful transfer to the oracle itself, for which sent = 0.
  | withdraw (s : Reserve) (n sent : Nat) : History s → n ≤ s.free → sent ≤ n →
      History ⟨s.free-n,s.stake,s.cash-sent⟩
  -- Transfers between internal accounts, dust, allowance changes and a
  -- failed push followed by an internal credit all preserve these totals.
  | unchanged (s : Reserve) : History s → History s
  | game (s : Reserve) (c : Change) (internal credited : Nat) : History s → Game c →
      c.old ≤ s.stake → credited ≤ c.credited → internal ≤ c.taken → internal ≤ s.free+credited →
      History ⟨s.free+credited-internal,s.stake-c.old+c.next,s.cash+(c.taken-internal)⟩

theorem History.covered (h : History s) : s.covered := by
  induction h with
  | deploy => exact Nat.le_refl 0
  | donated _ _ _ ih => unfold Reserve.covered at *; dsimp only; omega
  | deposit _ _ _ ih => unfold Reserve.covered at *; dsimp only; omega
  | withdraw _ _ _ _ _ ih => unfold Reserve.covered at *; dsimp only; omega
  | unchanged _ _ ih => exact ih
  | game _ _ _ _ _ flow _ _ _ _ ih =>
    have := flow.financed
    unfold Reserve.covered at *
    dsimp only
    omega

-- _dust adds a virtual sentinel. _credit creates it on first credit and
-- adds the amount to an existing slot. Direct report credits use +=.
theorem sentinel (word amount : Nat) :
    (if word = 0 then 1 else word) - 1 = word - 1 ∧
    (if word = 0 then amount+1 else word+amount) - 1 = word-1+amount ∧
    (word+amount)-1 ≤ word-1+amount := by
  by_cases zero : word = 0 <;> simp [zero] <;> omega

def withdrawable (words : List Nat) : Nat := (words.map (· - 1)).sum

private theorem slot_le {word : Nat} {words : List Nat} (member : word ∈ words) :
    word-1 ≤ withdrawable words := by
  induction words with
  | nil => simp at member
  | cons w tail ih =>
    simp only [List.mem_cons] at member
    change word-1 ≤ (w-1) + withdrawable tail
    rcases member with rfl | rest
    · omega
    · have := ih rest; omega

/-- Closing projection reads refer to the same oracle, token and cut.
    The two sides of the funding inequality are derived independently. -/
structure Closing (e : Escrow) (s : Accounts) (oracle token : Address) where
  reserve : Reserve
  trace : History reserve
  holderWords : List Nat
  free : reserve.free = withdrawable holderWords
  selected : s.holder e.account token ∈ holderWords
  cash : reserve.cash = s.balances token oracle

theorem Closing.funded (c : Closing e s oracle token) :
    released e (view e s) token ≤ s.balances token oracle := by
  have cov := c.trace.covered
  unfold Reserve.covered at cov
  have slot := slot_le c.selected
  rw [← c.free] at slot
  unfold released view
  dsimp only
  exact Nat.le_trans (Nat.min_le_right ..) (c.cash ▸ (by omega : s.holder e.account token-1 ≤ c.reserve.cash))

/-- A directly funded shared-feed report starts with either untouched sentinel
    form and arbitrary prior oracle cash. After its ordinary undisputed settlement
    the slot is covered by the actual deposit. No aggregate History is required. -/
theorem first_settlement {e : Escrow} {s : Accounts} {oracle token : Address}
    (priorWord priorCash reportAmount : Nat) (empty : priorWord ≤ 1)
    (credit : s.holder e.account token = (if priorWord = 0 then 1 else priorWord) + reportAmount)
    (cash : s.balances token oracle = priorCash+reportAmount) :
    released e (view e s) token ≤ s.balances token oracle := by
  apply Nat.le_trans (Nat.min_le_right ..)
  change s.holder e.account token - 1 ≤ _
  rw [credit, cash]
  split <;> omega

/-- External funding for a replacement by a distinct disputer pays the old
    reporter on the swapped asset before final settlement. -/
theorem first_dispute_credit {e : Escrow} {s : Accounts} {oracle token : Address}
    (priorCash old next fee protocol : Nat)
    (credit : s.holder e.account token = 1 + (2*old+fee))
    (cash : s.balances token oracle = priorCash + old + (next+old+fee+protocol)) :
    released e (view e s) token ≤ s.balances token oracle := by
  apply Nat.le_trans (Nat.min_le_right ..)
  change s.holder e.account token - 1 ≤ _
  rw [credit, cash]
  omega

/-- The selected token's actual reads and successful exact sends are
    represented by the ready adapter; the eligible public caller is arbitrary. -/
theorem catalogue {e : Escrow} {s : Accounts} {oracle token other recipient : Address}
    (c : Closing e s oracle token) (supply : Supply s token)
    (supported : token = e.collateral ∨ token = e.rep) (different : other ≠ token)
    (distinct : oracle ≠ e.account) (outside : recipient ≠ e.account) (nz : recipient ≠ 0)
    (word : s.holder e.account token ≤ maxWord) :
    (∀ caller, (∃ out, runSingle e oracle s caller token recipient CanonicalWithdrawal.ready = .ok out) ↔
      caller = e.sponsor ∨ recipient = e.sponsor) ∧
    ∀ prior, (∃ pending, prior = .error pending) → ∀ caller, (caller = e.sponsor ∨ recipient = e.sponsor) →
      ∃ out, runSingle e oracle (atomic s prior) caller token recipient CanonicalWithdrawal.ready = .ok out ∧
        (recipient ≠ e.sponsor → caller = e.sponsor) ∧ Accounting e oracle s out token recipient ∧
        out.holder e.account other = s.holder e.account other ∧
        (∀ a, out.balances other a = s.balances other a) := by
  refine ⟨fun caller => (delivery supported supply distinct outside nz word c.funded caller).1, ?_⟩
  intro prior failed caller permitted
  exact (retry_selected failed supported different supply distinct outside nz word c.funded caller permitted).2

end Inv58.SupportedDelivery

#print axioms Inv58.SupportedDelivery.available
#print axioms Inv58.SupportedDelivery.delivery
#print axioms Inv58.SupportedDelivery.retry_selected
#print axioms Inv58.SupportedDelivery.Game.financed
#print axioms Inv58.SupportedDelivery.History.covered
#print axioms Inv58.SupportedDelivery.sentinel
#print axioms Inv58.SupportedDelivery.Closing.funded
#print axioms Inv58.SupportedDelivery.first_settlement
#print axioms Inv58.SupportedDelivery.first_dispute_credit
#print axioms Inv58.SupportedDelivery.catalogue
