import GenesisSupply

set_option autoImplicit false

namespace Inv58.GenesisSupply

open OpeningReads Withdrawal GenesisWithdrawal

-- One token creation, Zoltar constructor registration, and call prefix ending
-- at this checkpoint. The registration argument is the initialized address.
structure Deployment (_checkpoint : Boundary) where
  token : Address
  tokenNonzero : token ≠ 0
  zoltar : Address
  initialHolders : List Nat
  initialBalances : List Word
  initial : MintState
  created : deployState initialHolders initialBalances = some initial
  frames : List (List Call × Bool)

def Deployment.state {checkpoint : Boundary} (d : Deployment checkpoint) :=
  history d.initial d.frames

def Deployment.theoretical {checkpoint : Boundary} (d : Deployment checkpoint) : Word :=
  ⟨d.initial.accumulator, by
    have word := (history_backed d.created d.frames).2.1
    unfold Inv64.CanonicalRescue.maxWord at word
    exact Nat.lt_of_le_of_lt word (by decide)⟩

-- These equalities connect authenticated reads to the endpoint of the same
-- indexed deployment history. Each read is keyed by the registered address.
structure Observation {checkpoint : Boundary} (s : Reads checkpoint)
    (d : Deployment checkpoint) : Prop where
  registry : s.childToken d.zoltar 0 = some d.token
  runtime : s.runtime d.token = some (compiledGenesis d.theoretical.val)
  balance : ∀ a, s.balance d.token a = d.state.balanceOf a
  total : s.supply d.token = d.state.totalSupply

variable {checkpoint : Boundary} {s : Reads checkpoint} {d : Deployment checkpoint}

theorem opening_census (obs : Observation s d) (accounts : List Nat) (distinct : accounts.Nodup) :
    (accounts.map (s.balance d.token)).sum ≤ s.supply d.token ∧
      s.supply d.token = d.theoretical.val := by
  rw [obs.total, List.map_congr_left (fun a _ => obs.balance a)]
  exact ⟨(history_census d.created d.frames accounts distinct).1,
    (history_census d.created d.frames accounts distinct).2.1⟩

def repEvidence (obs : Observation s d) : RepEvidence s d.zoltar (.genesisStandIn d.token) := by
  refine .genesis d.theoretical d.token obs.runtime ?_ ?_
  · exact (opening_census obs [] (by simp)).2
  · intro a b c ab cb
    by_cases ca : c = a
    · have h := (opening_census obs [a, b] (by simp [ab])).1
      rw [(opening_census obs [] (by simp)).2] at h
      simpa [ca] using h
    · have h := (opening_census obs [a, b, c] (by simp [ab, Ne.symm ca, Ne.symm cb])).1
      rw [(opening_census obs [] (by simp)).2] at h
      simpa [ca, Nat.add_assoc] using h

-- The remaining public opening reads are the existing installation premises.
structure WithdrawalOpening (s : Reads checkpoint) (receiver factory token : Address) where
  oracleImage : String
  feedImplementationImage : String
  escrowImage : String
  oracleRuntime : RuntimeMatch s (s.escrow receiver).oracle oracleImage
  feedRuntime : s.runtime (s.escrow receiver).feed = some (s.feed (s.escrow receiver).feed).runtime
  feedImplementationRuntime :
    RuntimeMatch s (s.feed (s.escrow receiver).feed).implementation.val feedImplementationImage
  escrowRuntime : RuntimeMatch s receiver escrowImage
  wethRuntime : s.runtime (s.escrow receiver).collateral = some Inv59Installation.compiledWeth
  universeBinding : (s.feed (s.escrow receiver).feed).universeId.val = 0
  originBinding : (s.escrow receiver).rep = token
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
  separate : (s.escrow receiver).oracle ≠ receiver
  distinct : (s.escrow receiver).rep ≠ (s.escrow receiver).collateral
  freshForSponsor : (s.escrow receiver).sponsor ≠ receiver

variable {receiver factory : Address}

def installed (obs : Observation s d) (factoryZoltar : s.factoryZoltar factory = d.zoltar)
    (opening : WithdrawalOpening s receiver factory d.token) :
    GenesisWithdrawal.InstalledAt s receiver factory where
  origin := .genesisStandIn d.token
  repEvidence := factoryZoltar.symm ▸ repEvidence obs
  registered := factoryZoltar.symm ▸ obs.registry
  oracleImage := opening.oracleImage
  feedImplementationImage := opening.feedImplementationImage
  escrowImage := opening.escrowImage
  oracleRuntime := opening.oracleRuntime
  feedRuntime := opening.feedRuntime
  feedImplementationRuntime := opening.feedImplementationRuntime
  escrowRuntime := opening.escrowRuntime
  wethRuntime := opening.wethRuntime
  universeBinding := opening.universeBinding
  originBinding := opening.originBinding
  configured := opening.configured
  factoryConfigured := opening.factoryConfigured
  feedRegistered := opening.feedRegistered
  oracleBinding := opening.oracleBinding
  repBinding := opening.repBinding
  collateralBinding := opening.collateralBinding
  oracleNonzero := opening.oracleNonzero
  collateralNonzero := opening.collateralNonzero
  repNonzero := opening.repNonzero
  escrowNonzero := opening.escrowNonzero
  separate := opening.separate
  distinct := opening.distinct
  freshForSponsor := opening.freshForSponsor

theorem public_genesis_withdrawal (obs : Observation s d)
    (factoryZoltar : s.factoryZoltar factory = d.zoltar)
    (opening : WithdrawalOpening s receiver factory d.token)
    {caller recipient : Address} {out : Accounts}
    (call : (installed obs factoryZoltar opening).single
      (s.accounts receiver) caller d.token recipient = .ok out) :
    let e := s.escrowAt receiver
    let o := oracle s receiver
    authorized e caller d.token recipient ∧
    (recipient ≠ e.sponsor → caller = e.sponsor) ∧
    Accounting e o (s.accounts receiver) out d.token recipient ∧
    out.balances d.token o =
      (if recipient = o then s.balance d.token o + s.balance d.token receiver
       else s.balance d.token o - (s.holder o receiver d.token - 1)) :=
  single_delivery (installed obs factoryZoltar opening) call

end Inv58.GenesisSupply
