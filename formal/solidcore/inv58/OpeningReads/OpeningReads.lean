import SupplyHistory
import Installation

set_option autoImplicit false

namespace Inv58.OpeningReads

open CanonicalWithdrawal Withdrawal
open Inv64.SupplyHistory (ChildCheckpoint)
abbrev Word := Fin (2 ^ 256)
abbrev Boundary := Inv59Installation.Checkpoint

structure EscrowRead where
  sponsor : Address
  oracle : Address
  feed : Address
  collateral : Address
  rep : Address

structure FeedRead where
  pool : Address
  oracle : Address
  collateral : Address
  implementation : Inv59Installation.Address
  universeId : Inv59Installation.Universe
  rep : Inv59Installation.Address

def FeedRead.runtime (f : FeedRead) : String :=
  Inv59Installation.cloneRuntime f.implementation
    (Inv59Installation.fixedHex 62 f.universeId.val ++ Inv59Installation.fixedHex 40 f.rep.val)

-- One pre-call state, keyed first by the contract executing the read.
structure Reads (_boundary : Boundary) where
  code : Address → Option Code
  runtime : Address → Option String
  childToken : Address → Nat → Option Address
  poolCollateral : Address → Address
  factoryZoltar : Address → Address
  factoryOracle : Address → Address
  poolFeed : Address → Address → Nat → Option Address
  escrow : Address → EscrowRead
  feed : Address → FeedRead
  tokenHolder : Address → Address → Address → Word
  tokenBalance : Address → Address → Word
  tokenSupply : Address → Word

variable {boundary : Boundary}

def Reads.registry (s : Reads boundary) : Registry where
  code := s.code
  childToken := s.childToken
  collateral := s.poolCollateral
  factoryZoltar := s.factoryZoltar
  factoryOracle := s.factoryOracle
  poolFeed := s.poolFeed
  cloneBindings := fun feed => ((s.feed feed).universeId.val, (s.feed feed).rep.val)

def Reads.holder (s : Reads boundary) (oracle owner token : Address) : Nat :=
  (s.tokenHolder oracle owner token).val

def Reads.balance (s : Reads boundary) (token owner : Address) : Nat :=
  (s.tokenBalance token owner).val

def Reads.supply (s : Reads boundary) (token : Address) : Nat :=
  (s.tokenSupply token).val

def Reads.escrowAt (s : Reads boundary) (receiver : Address) : Escrow :=
  let e := s.escrow receiver
  ⟨receiver, e.sponsor, e.collateral, e.rep⟩

-- The reference images are attested with the actual constructor immutables
-- substituted. WETH9 and the feed forwarder have computed reference images.
structure RuntimeImages where
  oracle : String
  feedImplementation : String
  escrow : String
  childRep : String

structure RuntimeMatch (s : Reads boundary) (account : Address) (image : String) : Prop where
  nonempty : image ≠ ""
  exactCode : s.runtime account = some image

structure InstalledAt (s : Reads boundary) (receiver factory : Address) (images : RuntimeImages) where
  oracleCode : s.code (s.escrow receiver).oracle = some .oracle
  feedCode : s.code (s.escrow receiver).feed = some .feed
  escrowCode : s.code receiver = some .escrow
  repCode : s.code (s.escrow receiver).rep = some .childRep
  wethCode : s.code (s.escrow receiver).collateral = some .weth9
  oracleRuntime : RuntimeMatch s (s.escrow receiver).oracle images.oracle
  feedRuntime : s.runtime (s.escrow receiver).feed = some (s.feed (s.escrow receiver).feed).runtime
  feedImplementationRuntime :
    RuntimeMatch s (s.feed (s.escrow receiver).feed).implementation.val images.feedImplementation
  escrowRuntime : RuntimeMatch s receiver images.escrow
  repRuntime : RuntimeMatch s (s.escrow receiver).rep images.childRep
  wethRuntime : s.runtime (s.escrow receiver).collateral = some Inv59Installation.compiledWeth
  child : (s.feed (s.escrow receiver).feed).universeId.val ≠ 0
  registered : let f := s.feed (s.escrow receiver).feed
    s.childToken (s.factoryZoltar factory) f.universeId.val = some f.rep.val
  configured : let f := s.feed (s.escrow receiver).feed
    s.poolCollateral f.pool = f.collateral
  factoryConfigured : s.factoryOracle factory = (s.escrow receiver).oracle
  feedRegistered : let e := s.escrow receiver; let f := s.feed e.feed
    s.poolFeed factory f.pool f.universeId.val = some e.feed
  oracleBinding : (s.feed (s.escrow receiver).feed).oracle = (s.escrow receiver).oracle
  repBinding : (s.escrow receiver).rep = (s.feed (s.escrow receiver).feed).rep.val
  collateralBinding : (s.escrow receiver).collateral = (s.feed (s.escrow receiver).feed).collateral
  oracleNonzero : (s.escrow receiver).oracle ≠ 0
  collateralNonzero : (s.escrow receiver).collateral ≠ 0
  repNonzero : (s.escrow receiver).rep ≠ 0
  escrowNonzero : receiver ≠ 0
  freshForSponsor : (s.escrow receiver).sponsor ≠ receiver
  supplyHistory : ChildCheckpoint s.balance s.supply
  zoltar : s.factoryZoltar factory = supplyHistory.factory.address
  universeKey : (s.feed (s.escrow receiver).feed).universeId.val = supplyHistory.factory.key
  childRegistry : s.childToken supplyHistory.factory.address supplyHistory.factory.key =
    some supplyHistory.factory.creationAddress

variable {s : Reads boundary} {receiver factory : Address} {images : RuntimeImages}

def InstalledAt.installation (p : InstalledAt s receiver factory images) : Installation s.registry where
  zoltar := s.factoryZoltar factory
  factory := factory
  pool := (s.feed (s.escrow receiver).feed).pool
  universeId := (s.feed (s.escrow receiver).feed).universeId.val
  oracle := (s.escrow receiver).oracle
  feed := (s.escrow receiver).feed
  escrow := s.escrowAt receiver
  feedOracle := (s.feed (s.escrow receiver).feed).oracle
  feedCollateral := (s.feed (s.escrow receiver).feed).collateral
  feedRep := (s.feed (s.escrow receiver).feed).rep.val
  escrowOracle := (s.escrow receiver).oracle
  escrowFeed := (s.escrow receiver).feed
  oracleCode := p.oracleCode
  feedCode := p.feedCode
  escrowCode := p.escrowCode
  repCode := p.repCode
  wethCode := p.wethCode
  child := p.child
  registered := p.registered
  configured := p.configured
  zoltarBinding := rfl
  cloneBinding := rfl
  factoryConfigured := p.factoryConfigured
  feedRegistered := p.feedRegistered
  feedOracleBinding := p.oracleBinding
  escrowOracleBinding := p.oracleBinding.symm
  escrowFeedBinding := rfl
  escrowRepBinding := p.repBinding
  escrowCollateralBinding := p.collateralBinding
  oracleNonzero := p.oracleNonzero
  collateralNonzero := p.collateralNonzero
  repNonzero := p.repNonzero
  escrowNonzero := p.escrowNonzero
  freshForSponsor := p.freshForSponsor

def Reads.accounts (s : Reads boundary) (receiver : Address) : Accounts :=
  ⟨s.holder (s.escrow receiver).oracle, s.balance⟩

def InstalledAt.checkpoint (p : InstalledAt s receiver factory images) : Checkpoint p.installation :=
  let opening : Inv64.SupplyHistory.Withdrawal.Opening p.installation s.holder s.balance s.supply := {
    child := p.supplyHistory
    zoltar := p.zoltar
    universeKey := p.universeKey
    repToken := by
      have registered := p.registered
      dsimp at registered
      rw [p.zoltar, p.universeKey, p.childRegistry] at registered
      exact p.repBinding.trans (Option.some.inj registered).symm
    holderWord := fun token => Nat.le_pred_of_lt (s.tokenHolder (s.escrow receiver).oracle receiver token).isLt
    otherWord := fun token _ owner => Nat.le_pred_of_lt (s.tokenBalance token owner).isLt
  }
  opening.checkpoint

-- The public calls use raw token addresses. The canonical pair runs with
-- the computed checkpoint. Unsupported addresses are rejected by the guard.
def Reads.single (s : Reads boundary) (receiver caller token recipient : Address) : Frame :=
  runSingle (s.escrowAt receiver) (s.escrow receiver).oracle (s.accounts receiver)
    caller token recipient ready

def Reads.batch (s : Reads boundary) (receiver : Address) : Frame :=
  runBoth (s.escrowAt receiver) (s.escrow receiver).oracle (s.accounts receiver) ready ready

theorem opening_inputs (p : InstalledAt s receiver factory images) (t : Token) :
    let token := t.address p.installation
    let oracle := (s.escrow receiver).oracle
    p.checkpoint.accounts = s.accounts receiver ∧
    released (s.escrowAt receiver) (view (s.escrowAt receiver) p.checkpoint.accounts) token =
      s.holder oracle receiver token - 1 ∧
    p.checkpoint.accounts.balances token receiver = s.balance token receiver := by
  have word := p.checkpoint.holderWord (t.address p.installation)
  refine ⟨rfl, ?_, rfl⟩
  exact Nat.min_eq_right (Nat.le_trans (Nat.sub_le _ _) word)

theorem authorized_from_reads (s : Reads boundary) (receiver caller token recipient : Address) :
    authorized (s.escrowAt receiver) caller token recipient ↔
      let e := s.escrow receiver
      (caller = e.sponsor ∨ recipient = e.sponsor) ∧ recipient ≠ receiver ∧
        (token = e.collateral ∨ token = e.rep) :=
  Iff.rfl

theorem rejected_single (s : Reads boundary) {receiver caller token recipient : Address}
    (denied : ¬ authorized (s.escrowAt receiver) caller token recipient) :
    s.single receiver caller token recipient = .error (s.accounts receiver) := by
  simp only [Reads.single, runSingle, ite_eq_right denied]

theorem single_from_reads (p : InstalledAt s receiver factory images) (caller recipient : Address)
    (t : Token) :
    s.single receiver caller (t.address p.installation) recipient =
      CanonicalWithdrawal.single p.checkpoint caller t recipient :=
  (single_eq p.checkpoint caller t recipient).symm

theorem batch_from_reads (p : InstalledAt s receiver factory images) :
    s.batch receiver = CanonicalWithdrawal.batch p.checkpoint :=
  (batch_eq p.checkpoint).symm

theorem single_delivery (p : InstalledAt s receiver factory images)
    {caller recipient : Address} {t : Token} {out : Accounts}
    (h : s.single receiver caller (t.address p.installation) recipient = .ok out) :
    let e := s.escrowAt receiver
    let oracle := (s.escrow receiver).oracle
    let token := t.address p.installation
    let idle := t.other.address p.installation
    authorized e caller token recipient ∧
    (recipient ≠ e.sponsor → caller = e.sponsor) ∧
    Accounting e oracle (s.accounts receiver) out token recipient ∧
    out.balances token oracle =
      (if recipient = oracle then s.balance token oracle + s.balance token receiver
       else s.balance token oracle - (s.holder oracle receiver token - 1)) ∧
    out.holder receiver idle = s.holder oracle receiver idle ∧
    (∀ owner, out.balances idle owner = s.balance idle owner) := by
  have result := CanonicalWithdrawal.single_success ((single_from_reads p caller recipient t).symm.trans h)
  have release := (opening_inputs p t).2.1
  change released p.installation.escrow (view p.installation.escrow p.checkpoint.accounts)
    (t.address p.installation) = _ at release
  rwa [release] at result

theorem single_restored (p : InstalledAt s receiver factory images)
    {caller recipient : Address} {t : Token} {pending : Accounts}
    (h : s.single receiver caller (t.address p.installation) recipient = .error pending) :
    atomic (s.accounts receiver) (s.single receiver caller (t.address p.installation) recipient) =
      s.accounts receiver := by
  rw [single_from_reads p] at h ⊢
  exact single_rollback h

theorem batch_delivery (p : InstalledAt s receiver factory images)
    {out : Accounts} (h : s.batch receiver = .ok out) :
    ∀ t : Token,
      let e := s.escrowAt receiver
      let oracle := (s.escrow receiver).oracle
      let token := t.address p.installation
      out.holder receiver token = min 1 (s.holder oracle receiver token) ∧
      out.balances token receiver = 0 ∧
      out.balances token e.sponsor =
        s.balance token e.sponsor + paid e oracle (s.accounts receiver) token e.sponsor :=
  batch_success ((batch_from_reads p).symm.trans h)

theorem batch_restored (p : InstalledAt s receiver factory images)
    {pending : Accounts} (h : s.batch receiver = .error pending) :
    atomic (s.accounts receiver) (s.batch receiver) = s.accounts receiver := by
  rw [batch_from_reads p] at h ⊢
  exact batch_rollback h

theorem independent_delivery (p : InstalledAt s receiver factory images)
    {t : Token} {pending out : Accounts} (failed : s.batch receiver = .error pending)
    (deliverable : s.single receiver (s.escrow receiver).sponsor (t.address p.installation)
      (s.escrow receiver).sponsor = .ok out) :
    atomic (s.accounts receiver) (s.batch receiver) = s.accounts receiver ∧
    (∀ caller, s.single receiver caller (t.address p.installation) (s.escrow receiver).sponsor = .ok out) ∧
    out.holder receiver (t.other.address p.installation) =
      s.holder (s.escrow receiver).oracle receiver (t.other.address p.installation) ∧
    (∀ owner, out.balances (t.other.address p.installation) owner = s.balance (t.other.address p.installation) owner) := by
  rw [batch_from_reads p] at failed ⊢
  rw [single_from_reads p] at deliverable
  obtain ⟨restored, delivered, idleHolder, idleBalances⟩ := independent_after_rollback failed deliverable
  exact ⟨restored, fun caller => (single_from_reads p caller _ t).trans (delivered caller),
    idleHolder, idleBalances⟩

end Inv58.OpeningReads
