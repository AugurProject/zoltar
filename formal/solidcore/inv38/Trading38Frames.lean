import Trading38Books
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
open Inv39

theorem Books.ofStorageEq {accounts : Nat → Prop} {s next : State} {b : Balances}
    (same : next.storage=s.storage) (before : Books accounts s b) : Books accounts next b := by
  have atSlot (slot : Nat) : next.loadSlot slot=s.loadSlot slot := by simp [State.loadSlot,same]
  exact ⟨fun a ha=>(atSlot _).trans (before.balances a ha),(atSlot _).trans before.issued⟩

/-- Writes outside the finite LP footprint frame both account balances and total supply. -/
theorem Books.outside {accounts : Nat → Prop} {s : State} {b : Balances}
    (before : Books accounts s b) (slot value : Nat)
    (apartBalances : ∀ a,accounts a → Shared.norm slot≠Shared.norm (balanceSlot a))
    (apartCounter : Shared.norm slot≠Shared.norm 2) : Books accounts (s.storeSlot slot value) b :=
  ⟨writeOutsideBalances _ _ _ _ _ _ before.balances apartBalances,
    (loadUnchanged _ _ _ _ apartCounter).trans before.issued⟩

def ZeroLP (accounts : Nat → Prop) (s : State) : Prop :=
  (∀ a,accounts a → s.loadSlot (balanceSlot a)=0) ∧ s.loadSlot 2=0

theorem zeroBooks (accounts : Nat → Prop) (s : State) (zero : ZeroLP accounts s) : Books accounts s [] :=
  ⟨zero.1,zero.2⟩

def initialWrites (s : State) (recipient scale : Nat) : State :=
  let first := afterTo (afterFrom s 0 minimum) lock minimum
  afterTo (afterFrom first 0 (scale-minimum)) recipient (scale-minimum)

/-- Both source mint writes, including a recipient equal to the lock, establish the initialized books. -/
theorem initializedBooks (accounts : Nat → Prop) (s : State) (recipient scale : Nat)
    (sep : Separation accounts) (lockSeen : accounts lock) (recipientSeen : accounts recipient)
    (recipientNonzero : recipient≠0) (enough : minimum<scale) (fits : scale<R) (zero : ZeroLP accounts s) :
    Books accounts (initialWrites s recipient scale) (initialized recipient scale) := by
  have first := mintedBooks accounts s [] lock minimum sep lockSeen (by decide) (zeroBooks accounts s zero) (by decide)
  have nextFit : total (mint lock minimum [])+(scale-minimum)<R := by
    change total (setBalance lock (balance lock []+minimum) [])+(scale-minimum)<R
    rw [Inv39.mint]
    change 0+minimum+(scale-minimum)<R
    omega
  exact mintedBooks accounts _ (mint lock minimum []) recipient (scale-minimum) sep recipientSeen
    recipientNonzero first nextFit

theorem physicalInitialization (accounts : Nat → Prop) (s : State) (recipient scale : Nat)
    (sep : Separation accounts) (lockSeen : accounts lock) (recipientSeen : accounts recipient)
    (recipientNonzero : recipient≠0) (enough : minimum<scale) (fits : scale<R) (zero : ZeroLP accounts s) :
    (initialWrites s recipient scale).loadSlot 2=scale ∧
      minimum≤(initialWrites s recipient scale).loadSlot (balanceSlot lock) := by
  have books := initializedBooks accounts s recipient scale sep lockSeen recipientSeen recipientNonzero enough fits zero
  have pureInit := initialization recipient scale enough
  exact ⟨books.issued.trans pureInit.1,(books.balances lock lockSeen).symm ▸ pureInit.2⟩

end Trading38
