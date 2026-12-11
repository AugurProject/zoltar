import Inv39Balances
namespace Trading38
open Inv39
abbrev lock : Nat := 1
abbrev minimum : Nat := 1000
abbrev wordLimit : Nat := 2^256
def mint (dst amount : Nat) (b : Balances) := setBalance dst (balance dst b+amount) b
def burn (src amount : Nat) (b : Balances) := setBalance src (balance src b-amount) b
def initialized (recipient scale : Nat) := mint recipient (scale-minimum) (mint lock minimum [])

/-- The source debits before crediting, including when both endpoints coincide. -/
theorem transferLock (src dst amount : Nat) (b : Balances)
    (ordinary : src=lock → amount=0) :
    balance lock b≤balance lock (move src dst amount b) := by
  have debit : balance lock (setBalance src (balance src b-amount) b)=balance lock b := by
    rw [balanceSet]
    split
    next same => subst src;rw [ordinary rfl];simp
    next => rfl
  unfold move
  rw [balanceSet]
  split
  next same => subst dst;rw [debit];omega
  next => rw [debit];exact Nat.le_refl _

theorem mintLock (dst amount : Nat) (b : Balances) : balance lock b≤balance lock (mint dst amount b) := by
  unfold mint
  rw [balanceSet]
  split
  next same => subst dst;omega
  next => exact Nat.le_refl _

theorem burnLock (src amount : Nat) (b : Balances) (ordinary : src=lock → amount=0) :
    balance lock (burn src amount b)=balance lock b := by
  unfold burn
  rw [balanceSet]
  split
  next same => subst src;rw [ordinary rfl];simp
  next => rfl

theorem initialization (recipient scale : Nat) (enough : minimum<scale) :
    total (initialized recipient scale)=scale ∧ minimum≤balance lock (initialized recipient scale) := by
  constructor
  · unfold initialized mint
    rw [Inv39.mint,Inv39.mint]
    change 0+minimum+(scale-minimum)=scale
    omega
  · have start : balance lock (mint lock minimum [])=minimum := by
      unfold mint
      rw [balanceSet,ite_eq_left rfl]
      rfl
    have monotone := mintLock recipient (scale-minimum) (mint lock minimum [])
    rw [start] at monotone
    exact monotone

theorem initializationToLock (scale : Nat) (enough : minimum<scale) :
    balance lock (initialized lock scale)=scale := by
  simp only [initialized,mint,balanceSet,ite_true]
  change minimum+(scale-minimum)=scale
  omega

/-- Successful LP ledger changes. Ordinary lock ownership permits zero-value calls from the lock,
    but no positive debit authorized by the lock address. -/
inductive History : Balances → Balances → Prop where
  | refl (b : Balances) : History b b
  | mint {start b : Balances} (h : History start b) (dst amount : Nat)
      (nonzero : dst≠0) (fits : total b+amount<wordLimit) : History start (Trading38.mint dst amount b)
  | transfer {start b : Balances} (h : History start b) (src dst amount : Nat)
      (fromNonzero : src≠0) (toNonzero : dst≠0) (enough : amount≤balance src b)
      (ordinary : src=lock → amount=0) : History start (move src dst amount b)
  | burn {start b : Balances} (h : History start b) (src amount : Nat)
      (nonzero : src≠0) (enough : amount≤balance src b)
      (ordinary : src=lock → amount=0) : History start (Trading38.burn src amount b)

theorem History.lockMonotone {start post : Balances} (h : History start post) :
    balance lock start≤balance lock post := by
  induction h with
  | refl => exact Nat.le_refl _
  | mint h dst amount _ _ ih => exact Nat.le_trans ih (mintLock dst amount _)
  | transfer h src dst amount _ _ _ ordinary ih => exact Nat.le_trans ih (transferLock src dst amount _ ordinary)
  | burn h src amount _ _ ordinary ih => rw [burnLock src amount _ ordinary];exact ih

theorem History.fits {start post : Balances} (h : History start post) (fit : total start<wordLimit) :
    total post<wordLimit := by
  induction h with
  | refl => exact fit
  | mint h dst amount _ fits _ => exact (Inv39.mint dst amount _).symm ▸ fits
  | transfer h src dst amount _ _ enough _ ih => rw [movePreserves src dst amount _ enough];exact ih
  | burn h src amount _ enough _ ih =>
    rw [Trading38.burn,Inv39.burn src amount _ enough]
    exact Nat.lt_of_le_of_lt (Nat.sub_le _ _) ih

/-- Every initialized history keeps the minimum lock and a nonzero supply; initialization cannot reset. -/
theorem permanent (recipient scale : Nat) (enough : minimum<scale) (fit : scale<wordLimit)
    (post : Balances) (history : History (initialized recipient scale) post) :
    minimum≤balance lock post ∧ minimum≤total post ∧ total post<wordLimit ∧ total post≠0 := by
  have initial := initialization recipient scale enough
  have locked := Nat.le_trans initial.2 history.lockMonotone
  have supply := Nat.le_trans locked (balanceLE lock post)
  have bounded := history.fits (initial.1.symm ▸ fit)
  have nonzero : total post≠0 := by
    have positive : 0<minimum := by decide
    omega
  exact ⟨locked,supply,bounded,nonzero⟩

/-- Sending additional LP tokens to the lock increases its balance by precisely the transferred amount. -/
theorem transferToLock (src amount : Nat) (b : Balances) (apart : src≠lock) :
    balance lock (move src lock amount b)=balance lock b+amount := by
  simp [move,balanceSet,Ne.symm apart]

#print axioms permanent
#print axioms initializationToLock
#print axioms transferToLock
end Trading38
