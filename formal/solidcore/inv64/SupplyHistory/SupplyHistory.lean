import FactoryHistory
import CanonicalRescue
import Canonical

set_option autoImplicit false

namespace Inv64.SupplyHistory

open Inv39
open Inv39.FactoryHistory
open CanonicalRescue (Binding Observation TokenState ordinaryRescue)

-- Both readers observe the same committed checkpoint as the history endpoint.
structure ChildCheckpoint (balanceOf : Nat → Nat → Nat) (totalSupply : Nat → Nat) where
  factory : Factory
  entries : List Entry
  child : Child
  history : History factory none entries (some child)
  balanceRead : ∀ account, balanceOf factory.creationAddress account = balance account child.token.balances
  supplyRead : totalSupply factory.creationAddress = child.token.circulating

private theorem balance_other (rows : Balances) {excluded account : Nat} (distinct : account ≠ excluded) :
    balance account (other excluded rows) = balance account rows := by
  induction rows with
  | nil => rfl
  | cons row rest ih =>
    by_cases excludedRow : row.1 = excluded
    · simpa [balance, other, List.filter_cons, excludedRow, Ne.symm distinct] using ih
    · by_cases atAccount : row.1 = account <;>
        simp_all [balance, other]

theorem balanceBudget {balanceOf : Nat → Nat → Nat} {totalSupply : Nat → Nat}
    (p : ChildCheckpoint balanceOf totalSupply) (a b : Nat) (distinct : a ≠ b)
    (recipient : Nat) (outside : recipient ≠ b) :
    balanceOf p.factory.creationAddress a + balanceOf p.factory.creationAddress b +
      (if recipient = a then 0 else balanceOf p.factory.creationAddress recipient)
      ≤ totalSupply p.factory.creationAddress ∧
    totalSupply p.factory.creationAddress ≤ CanonicalRescue.maxWord := by
  obtain ⟨circulation, cap, word⟩ := validAtPrefix p.history
  have supply := p.supplyRead
  refine ⟨?_, ?_⟩
  · rw [p.balanceRead, p.balanceRead, supply, circulation]
    have first := splitTotal a p.child.token.balances
    have second := splitTotal b (other a p.child.token.balances)
    rw [balance_other _ (Ne.symm distinct)] at second
    split
    · omega
    next separate =>
      rw [p.balanceRead, ← balance_other p.child.token.balances separate,
        ← balance_other (other a p.child.token.balances) outside]
      have remaining := balanceLE recipient (other b (other a p.child.token.balances))
      omega
  · unfold Current.wordLimit at word
    unfold CanonicalRescue.maxWord
    omega

theorem ordinaryRescue_success {m : Market} {positions after : Nat → Position}
    {obs : Observation} {tokens : Nat → TokenState} {binding : Binding obs m positions tokens} {sender amount : Nat} {moved : TokenState}
    {balanceOf : Nat → Nat → Nat} {totalSupply : Nat → Nat}
    (p : ChildCheckpoint balanceOf totalSupply)
    (hu : m.uncertainty < oraclePrecision)
    (owner : (positions sender).owner = sender)
    (epoch : (positions sender).observedEpoch ≤ m.epoch)
    (distinct : sender ≠ binding.ledger)
    (origin : binding.origin = .child p.factory.key p.factory.creationAddress)
    (observedBalance : (tokens binding.token).balanceOf = balanceOf binding.token)
    (observedSupply : (tokens binding.token).totalSupply = totalSupply binding.token)
    (h : ordinaryRescue m positions tokens binding sender amount = some (after, moved)) :
    let before := positions sender
    let result := after sender
    let token := tokens binding.token
    m.fresh ∧ repair m.price m.uncertainty ≤ result.maxPrice ∧
    result.maxPrice = maxHealthy result.rep result.commitment m.multiplier ∧
    result.commitment = before.commitment ∧ result.id = before.id ∧
    result.owner = sender ∧ result.rep = before.rep + amount ∧
    result.mutationEpoch = m.epoch ∧
    liquidationStarted m result = 0 ∧ liquidationElapsed m result = 0 ∧
    moved.balanceOf sender + amount = token.balanceOf sender ∧
    moved.balanceOf binding.ledger = token.balanceOf binding.ledger + amount ∧
    moved.totalSupply = token.totalSupply ∧
    moved.allowance sender binding.ledger =
      (if token.allowance sender binding.ledger < CanonicalRescue.maxWord
       then token.allowance sender binding.ledger - amount
       else token.allowance sender binding.ledger) ∧
    (∀ a b, a ≠ sender ∨ b ≠ binding.ledger → moved.allowance a b = token.allowance a b) ∧
    (∀ a, a ≠ sender → after a = positions a) ∧
    (∀ a, a ≠ sender → a ≠ binding.ledger → moved.balanceOf a = token.balanceOf a) := by
  have selected : binding.token = p.factory.creationAddress := by
    simpa [origin, CanonicalRescue.Origin.token] using binding.tokenMatches
  obtain ⟨pair, supply⟩ := balanceBudget p sender binding.ledger distinct sender distinct
  simp at pair
  apply CanonicalRescue.ordinaryRescue_success hu owner epoch distinct _ _ h
  · rwa [observedBalance, observedSupply, selected]
  · rwa [observedSupply, selected]

namespace Withdrawal

open Inv58.CanonicalWithdrawal
open Inv58.Withdrawal (Accounts)

structure Opening {r : Inv58.CanonicalWithdrawal.Registry} (i : Installation r)
    (holder : Nat → Nat → Nat → Nat) (balanceOf : Nat → Nat → Nat)
    (totalSupply : Nat → Nat) where
  child : ChildCheckpoint balanceOf totalSupply
  zoltar : i.zoltar = child.factory.address
  universeKey : i.universeId = child.factory.key
  repToken : i.escrow.rep = child.factory.creationAddress
  holderWord : ∀ token, holder i.oracle i.escrow.account token ≤ Inv58.maxWord
  otherWord : ∀ token, token ≠ i.escrow.rep → ∀ owner, balanceOf token owner ≤ Inv58.maxWord

theorem repBudget {r : Inv58.CanonicalWithdrawal.Registry} {i : Installation r}
    {holder : Nat → Nat → Nat → Nat} {balanceOf : Nat → Nat → Nat} {totalSupply : Nat → Nat}
    (p : Opening i holder balanceOf totalSupply) (recipient : Nat) (outside : recipient ≠ i.escrow.account) :
    balanceOf i.escrow.rep i.oracle + balanceOf i.escrow.rep i.escrow.account +
      (if recipient = i.oracle then 0 else balanceOf i.escrow.rep recipient) ≤ Inv58.maxWord := by
  obtain ⟨budget, word⟩ := balanceBudget p.child i.oracle i.escrow.account (separate i) recipient outside
  rw [p.repToken]
  exact Nat.le_trans budget word

def Opening.checkpoint {r : Inv58.CanonicalWithdrawal.Registry} {i : Installation r}
    {holder : Nat → Nat → Nat → Nat} {balanceOf : Nat → Nat → Nat} {totalSupply : Nat → Nat}
    (p : Opening i holder balanceOf totalSupply) : Checkpoint i where
  holder := holder
  balances := balanceOf
  holderWord := p.holderWord
  repBudget := repBudget p
  balanceWord := fun token owner => by
    by_cases rep : token = i.escrow.rep
    · subst token
      rw [p.repToken, p.child.balanceRead]
      obtain ⟨circulation, _, _⟩ := validAtPrefix p.child.history
      have word := (balanceBudget p.child i.oracle i.escrow.account (separate i)
        i.oracle (separate i)).2
      rw [p.child.supplyRead, circulation] at word
      exact Nat.le_trans (balanceLE _ _) word
    · exact p.otherWord token rep owner

theorem single_eq {r : Inv58.CanonicalWithdrawal.Registry} {i : Installation r}
    {holder : Nat → Nat → Nat → Nat} {balanceOf : Nat → Nat → Nat} {totalSupply : Nat → Nat}
    (p : Opening i holder balanceOf totalSupply) (caller recipient : Nat) (t : Token) :
    single p.checkpoint caller t recipient =
      Inv58.Withdrawal.runSingle i.escrow i.oracle (Accounts.mk (holder i.oracle) balanceOf)
        caller (t.address i) recipient ready :=
  Inv58.CanonicalWithdrawal.single_eq p.checkpoint caller t recipient

theorem rep_withdrawal_success {r : Inv58.CanonicalWithdrawal.Registry} {i : Installation r}
    {holder : Nat → Nat → Nat → Nat} {balanceOf : Nat → Nat → Nat} {totalSupply : Nat → Nat}
    (p : Opening i holder balanceOf totalSupply) {caller recipient : Nat} {out : Accounts}
    (h : single p.checkpoint caller .rep recipient = .ok out) :
    Inv58.Withdrawal.Accounting i.escrow i.oracle (Accounts.mk (holder i.oracle) balanceOf)
      out i.escrow.rep recipient ∧
    out.balances i.escrow.rep i.oracle =
      (if recipient = i.oracle then balanceOf i.escrow.rep i.oracle + balanceOf i.escrow.rep i.escrow.account
       else balanceOf i.escrow.rep i.oracle - Inv58.released i.escrow
         (Inv58.Withdrawal.view i.escrow (Accounts.mk (holder i.oracle) balanceOf)) i.escrow.rep) := by
  obtain ⟨_, _, accounting, oracleBalance, _, _⟩ := Inv58.CanonicalWithdrawal.single_success h
  exact ⟨accounting, oracleBalance⟩

end Withdrawal
end Inv64.SupplyHistory
