import GenesisWithdrawal
import GenesisConstants

set_option autoImplicit false

namespace Inv58.GenesisSupply

open OpeningReads
open Inv39 (Balances balance total setBalance balanceSet balanceLE movePreserves)
open Inv64.CanonicalRescue (TokenState writeBalance transferFrom)

def census (rows : Balances) (accounts : List Nat) : Nat :=
  (accounts.map fun account => balance account rows).sum

private theorem balance_other (rows : Balances) {excluded account : Nat}
    (distinct : account ≠ excluded) :
    balance account (Inv39.other excluded rows) = balance account rows := by
  induction rows with
  | nil => rfl
  | cons row rest ih =>
    by_cases excludedRow : row.1 = excluded
    · simpa [balance, Inv39.other, List.filter_cons, excludedRow, Ne.symm distinct] using ih
    · by_cases atAccount : row.1 = account <;> simp_all [balance, Inv39.other]

theorem census_bound (accounts : List Nat) (distinct : accounts.Nodup) (rows : Balances) :
    census rows accounts ≤ total rows := by
  induction accounts generalizing rows with
  | nil => simp [census]
  | cons account rest ih =>
    obtain ⟨outside, unique⟩ := List.nodup_cons.mp distinct
    have same : rest.map (fun a => balance a (Inv39.other account rows)) =
        rest.map (fun a => balance a rows) :=
      List.map_congr_left fun a ha => balance_other rows (fun eq => outside (eq ▸ ha))
    have remaining := ih unique (Inv39.other account rows)
    unfold census at remaining
    rw [same] at remaining
    have split := Inv39.splitTotal account rows
    simp only [census, List.map_cons, List.sum_cons]
    omega

structure MintState where
  rows : Balances
  totalSupply : Nat
  accumulator : Nat

-- Remaining suffixes and the visited holder keys project the indexed Solidity
-- loop. Both the ERC20 supply update and the local accumulator are checked.
def mintLoop : List Nat → List Word → List Nat → MintState → Option MintState
  | [], [], _, state => some state
  | holder :: holders, amount :: amounts, seen, state =>
      if holder = 0 ∨ holder ∈ seen ∨ amount.val = 0 ∨
          Inv64.CanonicalRescue.maxWord < state.totalSupply + amount.val ∨
          Inv64.CanonicalRescue.maxWord < state.accumulator + amount.val ∨ genesisCap < state.accumulator + amount.val then
        none
      else
        mintLoop holders amounts (holder :: seen)
          ⟨setBalance holder ((balance holder state.rows + amount.val) % (Inv64.CanonicalRescue.maxWord + 1)) state.rows,
           state.totalSupply + amount.val, state.accumulator + amount.val⟩
  | _, _, _, _ => none

def deployState (initialHolders : List Nat) (initialBalances : List Word) : Option MintState :=
  if initialHolders.isEmpty || initialHolders.length != initialBalances.length then none
  else mintLoop initialHolders initialBalances [] ⟨[], 0, 0⟩

private theorem mintLoop_valid (holders : List Nat) (amounts : List Word) (seen : List Nat)
    {state result : MintState} (sum : total state.rows = state.totalSupply)
    (acc : state.accumulator = state.totalSupply) (word : state.totalSupply ≤ Inv64.CanonicalRescue.maxWord)
    (run : mintLoop holders amounts seen state = some result) :
    total result.rows = result.totalSupply ∧ result.accumulator = result.totalSupply ∧
      result.totalSupply = state.totalSupply + (amounts.map Fin.val).sum ∧ result.totalSupply ≤ Inv64.CanonicalRescue.maxWord := by
  induction holders generalizing amounts seen state with
  | nil =>
    cases amounts <;> simp [mintLoop] at run
    subst result
    exact ⟨sum, acc, by simp, word⟩
  | cons holder holders ih =>
    cases amounts with
    | nil => simp [mintLoop] at run
    | cons amount amounts =>
      simp only [mintLoop] at run
      split at run
      · contradiction
      next guard =>
        have limit : state.totalSupply + amount.val ≤ Inv64.CanonicalRescue.maxWord := by omega
        have individual := balanceLE holder state.rows
        have fits : balance holder state.rows + amount.val < Inv64.CanonicalRescue.maxWord + 1 := by omega
        rw [Nat.mod_eq_of_lt fits] at run
        have h := ih amounts (holder :: seen) (Inv39.mint _ _ _ |>.trans (congrArg (· + amount.val) sum))
          (congrArg (· + amount.val) acc) limit run
        simpa [Nat.add_assoc] using h

theorem initialize_valid {holders : List Nat} {amounts : List Word} {result : MintState}
    (run : deployState holders amounts = some result) :
    total result.rows = result.totalSupply ∧ result.accumulator = result.totalSupply ∧
      result.totalSupply = (amounts.map Fin.val).sum ∧ result.totalSupply ≤ Inv64.CanonicalRescue.maxWord := by
  unfold deployState at run
  split at run
  · contradiction
  · simpa using mintLoop_valid holders amounts [] rfl rfl (Nat.zero_le _) run

def MintState.token (state : MintState) : TokenState :=
  ⟨fun a => balance a state.rows, fun _ _ => 0, state.totalSupply⟩

inductive Read where
  | balanceOf (account : Nat)
  | allowance (owner spender : Nat)
  | totalSupply | theoreticalSupply | name | symbol | decimals

inductive Call where
  | transfer (sender recipient : Nat) (amount : Word)
  | transferFrom (spender sender recipient : Nat) (amount : Word)
  | approve (owner spender : Nat) (amount : Word)
  | read (method : Read)

def execute (state : TokenState) : Call → Option TokenState
  | .transfer sender recipient amount =>
      GenesisWithdrawal.transfer .genesisRep state sender recipient amount.val
  | .transferFrom spender sender recipient amount =>
      transferFrom state spender sender recipient amount.val
  | .approve owner spender amount =>
      if owner = 0 ∨ spender = 0 then none
      else some { state with allowance := fun a b =>
        if a = owner ∧ b = spender then amount.val else state.allowance a b }
  | .read _ => some state

theorem approve_frame {state result : TokenState} {owner spender : Nat} {amount : Word}
    (call : execute state (.approve owner spender amount) = some result) :
    result.balanceOf = state.balanceOf ∧ result.totalSupply = state.totalSupply := by
  simp only [execute] at call
  split at call
  · contradiction
  · cases call
    exact ⟨rfl, rfl⟩

theorem read_frame (state : TokenState) (method : Read) :
    execute state (.read method) = some state := rfl

def projectCall (state : TokenState) (call : Call) : TokenState :=
  (execute state call).getD state

-- Successful and failed subcalls are projected in order. An enclosing revert
-- discards the entire pending state, including finite allowance spends.
def transaction (state : TokenState) (calls : List Call) (commits : Bool) : TokenState :=
  if commits then calls.foldl projectCall state else state

def history (initial : MintState) (frames : List (List Call × Bool)) : TokenState :=
  frames.foldl (fun state (calls, commits) => transaction state calls commits) initial.token

theorem enclosing_rollback (state : TokenState) (calls : List Call) :
    transaction state calls false = state := rfl

theorem self_transferFrom_balance {state result : TokenState} {spender sender : Nat}
    {amount : Word} (word : state.balanceOf sender ≤ Inv64.CanonicalRescue.maxWord)
    (call : execute state (.transferFrom spender sender sender amount) = some result) :
    result.balanceOf sender = state.balanceOf sender := by
  simp only [execute, transferFrom] at call
  split at call
  · contradiction
  next guard =>
    have funded : amount.val ≤ state.balanceOf sender := by omega
    have fits : state.balanceOf sender < Inv64.CanonicalRescue.maxWord + 1 := by omega
    cases call
    simp [writeBalance, Nat.sub_add_cancel funded, Nat.mod_eq_of_lt fits]

def Backed (state : TokenState) (supply : Nat) : Prop :=
  state.totalSupply = supply ∧ supply ≤ Inv64.CanonicalRescue.maxWord ∧
    ∃ rows : Balances, total rows = supply ∧ ∀ a, state.balanceOf a = balance a rows

private theorem move_backed {state : TokenState} {supply sender recipient amount : Nat}
    (backed : Backed state supply) (funded : amount ≤ state.balanceOf sender)
    (allowance : Nat → Nat → Nat) :
    let debited := writeBalance state.balanceOf sender (state.balanceOf sender - amount)
    Backed ⟨writeBalance debited recipient ((debited recipient + amount) % (Inv64.CanonicalRescue.maxWord + 1)),
      allowance, state.totalSupply⟩ supply := by
  obtain ⟨supplyEq, word, rows, sum, reads⟩ := backed
  let debited := setBalance sender (balance sender rows - amount) rows
  have enough : amount ≤ balance sender rows := reads sender ▸ funded
  have debitEq (a : Nat) :
      writeBalance state.balanceOf sender (state.balanceOf sender - amount) a = balance a debited := by
    simp [writeBalance, debited, balanceSet, reads]
  have sumMove := movePreserves sender recipient amount rows enough
  change total (setBalance recipient (balance recipient debited + amount) debited) = total rows at sumMove
  have limit := balanceLE recipient (setBalance recipient (balance recipient debited + amount) debited)
  rw [balanceSet, if_pos rfl, sumMove, sum] at limit
  have fits : balance recipient debited + amount < Inv64.CanonicalRescue.maxWord + 1 := by omega
  refine ⟨supplyEq, word, _, sumMove.trans sum, fun a => ?_⟩
  dsimp only
  rw [balanceSet]
  by_cases same : a = recipient
  · subst a
    rw [if_pos rfl]
    rw [show ∀ (f : Nat → Nat) (v : Nat), writeBalance f recipient v recipient = v by
      intro f v
      simp [writeBalance]]
    rw [debitEq, Nat.mod_eq_of_lt fits]
  · rw [if_neg same]
    rw [show ∀ (f : Nat → Nat) (v : Nat), writeBalance f recipient v a = f a by
      intro f v
      simp [writeBalance, same]]
    exact debitEq a

private theorem execute_backed {state result : TokenState} {supply : Nat} {call : Call}
    (backed : Backed state supply) (run : execute state call = some result) :
    Backed result supply := by
  cases call with
  | transfer sender recipient amount =>
    simp only [execute, GenesisWithdrawal.transfer, GenesisWithdrawal.TokenKind.canonical] at run
    split at run
    · contradiction
    next guard =>
      simp at run
      cases run
      exact move_backed backed (by omega) _
  | transferFrom spender sender recipient amount =>
    simp only [execute, transferFrom] at run
    split at run
    · contradiction
    next guard =>
      cases run
      exact move_backed backed (by omega) _
  | approve owner spender amount =>
    simp only [execute] at run
    split at run
    · contradiction
    · cases run
      exact backed
  | read method =>
    cases run
    exact backed

private theorem calls_backed (calls : List Call) {state : TokenState} {supply : Nat}
    (backed : Backed state supply) : Backed (calls.foldl projectCall state) supply := by
  induction calls generalizing state with
  | nil => exact backed
  | cons call calls ih =>
    apply ih
    unfold projectCall
    cases eq : execute state call with
    | none => simpa [eq] using backed
    | some result => simpa [eq] using execute_backed backed eq

private theorem frames_backed (frames : List (List Call × Bool)) {state : TokenState} {supply : Nat}
    (backed : Backed state supply) :
    Backed (frames.foldl (fun state (calls, commits) => transaction state calls commits) state) supply := by
  induction frames generalizing state with
  | nil => exact backed
  | cons frame frames ih =>
    apply ih
    change Backed (transaction state frame.1 frame.2) supply
    unfold transaction
    split
    · exact calls_backed frame.1 backed
    · exact backed

theorem history_backed {holders : List Nat} {amounts : List Word} {initial : MintState}
    (created : deployState holders amounts = some initial) (frames : List (List Call × Bool)) :
    Backed (history initial frames) initial.accumulator := by
  obtain ⟨sum, acc, _, word⟩ := initialize_valid created
  exact frames_backed frames ⟨acc.symm, acc.symm ▸ word, initial.rows, sum.trans acc.symm, fun _ => rfl⟩

theorem history_census {holders : List Nat} {amounts : List Word} {initial : MintState}
    (created : deployState holders amounts = some initial) (frames : List (List Call × Bool))
    (accounts : List Nat) (distinct : accounts.Nodup) :
    let state := history initial frames
    (accounts.map state.balanceOf).sum ≤ state.totalSupply ∧
      state.totalSupply = initial.accumulator ∧ initial.accumulator = (amounts.map Fin.val).sum := by
  obtain ⟨eq, _, rows, sum, balances⟩ := history_backed created frames
  have mapped := List.map_congr_left (l := accounts) (fun a _ => balances a)
  exact ⟨by rw [mapped, eq, ← sum]; exact census_bound accounts distinct rows, eq,
    (initialize_valid created).2.1.trans (initialize_valid created).2.2.1⟩

end Inv58.GenesisSupply
