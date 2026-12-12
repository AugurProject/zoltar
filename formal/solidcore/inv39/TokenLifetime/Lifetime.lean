import Inv39CurrentProof

namespace Inv39.TokenLifetime
open Current

/-- The selected token's calls, in execution order. An external frame can
return after catching a reverted child, or unwind its entire executed prefix. -/
inductive FrameTree where
  | token (selector : Selector) (amount : Nat) (returned : Bool)
  | idle
  | sequence (first second : FrameTree)
  | external (body : FrameTree) (returned : Bool)

def FrameTree.committedCalls : FrameTree → List (Option Selector × Nat)
  | .token selector amount true => [(some selector, amount)]
  | .sequence first second => first.committedCalls ++ second.committedCalls
  | .external body true => body.committedCalls
  | .token _ _ false | .external _ false | .idle => []

def FrameTree.attemptedMints : FrameTree → List Nat
  | .token .mint amount _ => [amount]
  | .sequence first second => first.attemptedMints ++ second.attemptedMints
  | .external body _ => body.attemptedMints
  | .token _ _ _ | .idle => []

/-- A successful token leaf runs the checked ERC20 projection. External
frames can make ordered calls and restore the entry state on rollback. -/
inductive Execution : Token → FrameTree → Token → Prop where
  | localCall {s t : Token} {selector amount} :
      selector ≠ .initialize →
      (change (some selector) amount).apply s.supply = some t.supply →
      t.valid → Execution s (.token selector amount true) t
  | idle (s : Token) : Execution s .idle s
  | failed (s : Token) (selector : Selector) (amount : Nat) :
      Execution s (.token selector amount false) s
  | sequence {s middle t : Token} {left right} :
      Execution s left middle → Execution middle right t → Execution s (.sequence left right) t
  | returned {s t : Token} {body} : Execution s body t → Execution s (.external body true) t
  | rolledBack {s tentative : Token} {body} :
      Execution s body tentative → Execution s (.external body false) s

theorem committedFold {s t : Token} {tree} (frame : Execution s tree t) :
    (tree.committedCalls.map entryChange).foldlM (fun acc ch => ch.apply acc) s.supply =
      some t.supply := by
  induction frame with
  | localCall _ effect _ => simpa [FrameTree.committedCalls, entryChange, List.foldlM] using effect
  | idle | failed | rolledBack => rfl
  | sequence _ _ left right => simp [FrameTree.committedCalls, List.foldlM_append, left, right]
  | returned _ body => exact body

theorem preservesValid {s t : Token} {tree} (frame : Execution s tree t)
    (valid : s.valid) : t.valid := by
  induction frame with
  | localCall _ _ final => exact final
  | idle | failed | rolledBack => exact valid
  | sequence _ _ left right => exact right (left valid)
  | returned _ body => exact body valid

def committedMintAmount (calls : List (Option Selector × Nat)) : Nat :=
  (calls.filterMap (fun entry => successfulMint entry.1 entry.2)).sum

theorem lifetime {cap : Nat} {t : Token} {tree}
    (fit : cap < wordLimit) (frame : Execution (initialized cap) tree t) :
    t.circulating ≤ t.theoretical ∧
    t.theoretical - t.circulating = cap - committedMintAmount tree.committedCalls ∧
    committedMintAmount tree.committedCalls ≤ cap := by
  have initValid : (initialized cap).valid := ⟨rfl, Nat.zero_le _, fit⟩
  have accounting := accountingHistory cap 0 (initialized cap).supply t.supply
    (tree.committedCalls.map entryChange) (by simp [initialized, Token.supply])
    initValid.2.1 (committedFold frame)
  refine ⟨(preservesValid frame initValid).2.1, ?_⟩
  simpa [committedMintAmount, mintSum, Token.supply] using! accounting

theorem noCommittedInitializer {s t : Token} {tree} (frame : Execution s tree t) :
    ∀ entry ∈ tree.committedCalls, entry.1 ≠ some .initialize := by
  induction frame with
  | localCall different _ _ =>
    intro entry mem
    obtain rfl := List.mem_singleton.mp mem
    exact fun eq => different (Option.some.inj eq)
  | idle | failed | rolledBack => simp [FrameTree.committedCalls]
  | sequence _ _ left right =>
    intro entry mem
    rcases List.mem_append.mp mem with a | b
    · exact left entry a
    · exact right entry b
  | returned _ body => exact body

theorem mintEffect {s t : Token} {amount : Nat} (call : Call s (some .mint) amount t) :
    t.theoretical = s.theoretical ∧ t.circulating = s.circulating + amount := by
  cases call with
  | mint => exact ⟨rfl, rfl⟩
  | transfer kind _ _ _ => simp at kind
  | frame _ h => simp [framingSelectors] at h

/-- The credited balance is read after the sender debit. The invariant
bounds the credit below the word modulus even when the addresses coincide. -/
theorem transferLedger {s t : Token} {selector : Selector} {amount : Nat}
    (kind : selector = .transfer ∨ selector = .transferFrom ∨
      selector = .transferWithAuthorization ∨ selector = .receiveWithAuthorization)
    (call : Call s (some selector) amount t) (valid : s.valid) :
    ∃ sender receiver, amount ≤ balance sender s.balances ∧
      t.balances = move sender receiver amount s.balances := by
  cases call with
  | mint | burn => simp at kind
  | frame _ framed =>
    obtain rfl | rfl | rfl | rfl := kind <;> simp [framingSelectors] at framed
  | transfer movement senderNonzero receiverNonzero funded =>
    rename_i sender receiver
    let debit := setBalance sender (balance sender s.balances - amount) s.balances
    have debitTotal : total debit = total s.balances - amount := Inv39.burn _ _ _ funded
    have creditBound := balanceLE receiver debit
    have senderBound := balanceLE sender s.balances
    obtain ⟨issued, solvent, fit⟩ := valid
    have creditFits : balance receiver debit + amount < wordLimit := by omega
    refine ⟨sender, receiver, funded, ?_⟩
    change setBalance receiver ((balance receiver debit + amount) % wordLimit) debit =
      setBalance receiver (balance receiver debit + amount) debit
    rw [Nat.mod_eq_of_lt creditFits]

theorem selfTransferBalances (account amount : Nat) (balances : Balances)
    (funded : amount ≤ balance account balances) (query : Nat) :
    balance query (move account account amount balances) = balance query balances := by
  by_cases same : query = account
  · subst query
    simp [move, balanceSet, Nat.sub_add_cancel funded]
  · simp [move, balanceSet, same]

theorem zeroTransferBalances (sender receiver : Nat) (balances : Balances) (query : Nat) :
    balance query (move sender receiver 0 balances) = balance query balances := by
  unfold move
  simp only [Nat.sub_zero, Nat.add_zero]
  have debit (who : Nat) :
      balance who (setBalance sender (balance sender balances) balances) = balance who balances := by
    rw [balanceSet]
    split
    · rename_i same
      subst who
      rfl
    · rfl
  rw [balanceSet, debit receiver, debit query]
  split
  · rename_i same
    subst query
    rfl
  · rfl

theorem rolledBackMints (tree : FrameTree) :
    (FrameTree.external tree false).attemptedMints = tree.attemptedMints ∧
    committedMintAmount (FrameTree.external tree false).committedCalls = 0 :=
  ⟨rfl, rfl⟩

/-- Two nested mint returns may both count, or the outer revert can discard
the entire prefix. The attempted amounts are retained in either case. -/
theorem nestedMints (first second : Nat) (returned : Bool) :
    let inner := FrameTree.external (.token .mint first true) true
    let outer := FrameTree.external (.sequence inner (.token .mint second true)) returned
    outer.attemptedMints = [first, second] ∧
    committedMintAmount outer.committedCalls = if returned then first + second else 0 := by
  cases returned <;> simp [FrameTree.attemptedMints, FrameTree.committedCalls,
    committedMintAmount, successfulMint]

end Inv39.TokenLifetime
