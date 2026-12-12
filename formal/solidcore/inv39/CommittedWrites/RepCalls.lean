import FactoryHistory
import Inv39Ledger
import Inv39UpdateBody

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Inv39.CommittedWrites
open Current FactoryHistory
set_option maxHeartbeats 4000000

def selectorName : Selector → String
  | .DOMAIN_SEPARATOR => "DOMAIN_SEPARATOR"
  | .allowance => "allowance"
  | .approve => "approve"
  | .authorizationState => "authorizationState"
  | .balanceOf => "balanceOf"
  | .burn => "burn"
  | .cancelAuthorization => "cancelAuthorization"
  | .decimals => "decimals"
  | .getTotalTheoreticalSupply => "getTotalTheoreticalSupply"
  | .initialize => "initialize"
  | .mint => "mint"
  | .name => "name"
  | .nonces => "nonces"
  | .permit => "permit"
  | .receiveWithAuthorization => "receiveWithAuthorization"
  | .repNumber => "repNumber"
  | .symbol => "symbol"
  | .totalSupply => "totalSupply"
  | .transfer => "transfer"
  | .transferFrom => "transferFrom"
  | .transferWithAuthorization => "transferWithAuthorization"
  | .universeId => "universeId"
  | .zoltar => "zoltar"

def token (s : State) (b : Balances) : Token :=
  ⟨s.loadSlot theoretical.slot, s.loadSlot circulating.slot, b⟩

private theorem modWord (n : Nat) (fit : n < R) : n % wordLimit = n :=
  Nat.mod_eq_of_lt fit

private theorem transferResult {A s post b src dst v sel} {caller owner : Nat}
    (book : Books A s b) (books : Books A post (move src dst v b))
    (enough : v ≤ balance src b) (sn : src ≠ 0) (dn : dst ≠ 0)
    (cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot)
    (fit : total b < R)
    (kind : sel = .transfer ∨ sel = .transferFrom ∨
      sel = .transferWithAuthorization ∨ sel = .receiveWithAuthorization) :
    ∃ b', Call (token s b) (some sel) v (token post b') ∧ Books A post b' ∧
      Route (some sel) ∧ (sel = .mint ∨ sel = .burn → caller = owner) := by
  let debit := setBalance src (balance src b - v) b
  have deb := Inv39.burn src v b enough
  have cred := balanceLE dst debit
  change total debit = total b - v at deb
  have creditFit : balance dst debit + v < R := by
    have := balanceLE src b
    omega
  have supply := books.issued.trans (movePreserves _ _ _ _ enough)
  refine ⟨_, ?_, books, .transfer sel kind, ?_⟩
  · have eq : token post (move src dst v b) =
        ⟨(token s b).theoretical, (token s b).circulating,
          setBalance dst ((balance dst debit + v) % wordLimit) debit⟩ := by
      rw [modWord _ creditFit]
      simp only [token, cap, supply, book.issued, move, debit]
    rw [eq]
    exact .transfer kind sn dn enough
  · intro h
    obtain rfl | rfl | rfl | rfl := kind <;> simp at h

private theorem frameResult {A s post b sel} {caller owner : Nat}
    (book : Books A s b) (books : Books A post b)
    (cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot)
    (frame : sel ∈ framingSelectors) :
    ∃ b', Call (token s b) (some sel) 0 (token post b') ∧ Books A post b' ∧
      Route (some sel) ∧ (sel = .mint ∨ sel = .burn → caller = owner) := by
  refine ⟨b, ?_, books, .frame sel frame, ?_⟩
  · have eq : token post b = token s b := by simp [token, cap, book.issued, books.issued]
    rw [eq]
    exact .frame _ _ frame
  · intro h
    obtain rfl | rfl := h <;> simp [framingSelectors] at frame

abbrev Edit := Nat × Nat

def applyWrites (s : State) (writes : List Edit) : State :=
  writes.foldl (fun state (slot, word) => state.storeSlot slot word) s

def Avoids (writes : List Edit) (query : Nat) : Prop :=
  ∀ edit ∈ writes, Shared.norm edit.1 ≠ Shared.norm query

theorem loadApplyWrites (s : State) (writes : List Edit) (query : Nat) (apart : Avoids writes query) :
    (applyWrites s writes).loadSlot query = s.loadSlot query := by
  induction writes generalizing s with
  | nil => rfl
  | cons edit rest ih =>
    rw [show applyWrites s (edit :: rest) = applyWrites (s.storeSlot edit.1 edit.2) rest from rfl,
      ih _ (fun e h => apart e (List.mem_cons_of_mem _ h))]
    exact loadUnchanged _ _ _ _ (apart _ List.mem_cons_self)

/-- Separation of the actual auxiliary writes, at normalized physical slots. -/
structure TokenFrame (A : Nat → Prop) (writes : List Edit) : Prop where
  cap : Avoids writes theoretical.slot
  supply : Avoids writes circulating.slot
  balances : ∀ a, A a → Avoids writes (balanceSlot a)

theorem tokenFrame {A s b writes} (frame : TokenFrame A writes) (book : Books A s b) :
    Books A (applyWrites s writes) b ∧
    (applyWrites s writes).loadSlot theoretical.slot = s.loadSlot theoretical.slot :=
  ⟨⟨fun a ha => (loadApplyWrites _ _ _ (frame.balances a ha)).trans (book.balances a ha),
    (loadApplyWrites _ _ _ frame.supply).trans book.issued⟩, loadApplyWrites _ _ _ frame.cap⟩

def update (s : State) (src dst amount : Nat) : State :=
  ERC20.afterTo (ERC20.afterFrom s src amount) dst amount

/-- The selected internal call is checked against the freshly lowered body.
The adapter supplies its actual return and the storage of the returned frame. -/
def updateRuntime (s : State) (src dst amount : Nat) : Runtime :=
  ({state := s, locals := []} : Runtime).withFrame
    [("src", .word src), ("dst", .word dst), ("amount", .word amount)]

def updateStatement : Source.Stmt :=
  .internalCall [] updateKey [.var "src", .var "dst", .var "amount"]

def UpdateRun (s : State) (src dst amount : Nat) (post : State) : Prop :=
  ∃ next, (Stmt.eval 50000 model.core.table model.core.context
    (updateRuntime s src dst amount) updateStatement).runWith [] = .ok (.normal next) ∧
    post.storage = next.state.storage

theorem updateStorage {s src dst amount post} (actual : UpdateRun s src dst amount post)
    (srcFit : src < 2^160) (dstFit : dst < 2^160) (amountFit : amount < R)
    (debit : ERC20.fromBounds s src amount)
    (credit : ERC20.toBounds (ERC20.afterFrom s src amount) dst amount) :
    post.storage = (update s src dst amount).storage := by
  obtain ⟨next, run, storage⟩ := actual
  obtain ⟨expected, exec, _, effect⟩ := ERC20.updateCall 49992 model.core.context
    (updateRuntime s src dst amount) src dst amount "src" "dst" "amount" rfl rfl rfl
    srcFit dstFit amountFit debit credit rfl rfl
  change Stmt.eval 50000 model.core.table model.core.context
    (updateRuntime s src dst amount) updateStatement = _ at exec
  rw [exec] at run
  have eq : expected = next := Result.normal.inj (Except.ok.inj run)
  exact storage.trans (eq ▸ effect)

def transferSelectors : List Selector :=
  [.transfer, .transferFrom, .transferWithAuthorization, .receiveWithAuthorization]

def allowanceSlot (holder spender : Nat) : Nat :=
  mappingStorageSlot (mappingStorageSlot 1 holder) spender

def authorizationSlot (holder nonce : Nat) : Nat :=
  mappingStorageSlot (mappingStorageSlot
    (0x7c5feaa67d5910f217fc9613c49444106dcda13e374711815b0e9fc3bc2df100 + 1) holder) nonce

/-- Solidity stores the authorization Bool in the low byte of its mapping word. -/
def consumeAuthorization (s : State) (src nonce : Nat) : Edit :=
  let slot := authorizationSlot src nonce
  (slot, (s.loadSlot slot / 256) * 256 + 1)

/-- The wrapper's decoded operands determine the internal update and the
auxiliary write. Signature recovery and the execution timestamp come from
the adapter's observations of the successful authorization branch. -/
structure Authorization (s : State) (src nonce : Nat) where
  timestamp : Nat
  validAfter : Nat
  validBefore : Nat
  signer : Nat
  started : validAfter < timestamp
  unexpired : timestamp < validBefore
  recovered : signer = src
  unused : s.loadSlot (authorizationSlot src nonce) % 256 = 0

inductive TransferRoute (s : State) :
    Nat → Selector → Nat → Nat → Nat → List Edit → Prop where
  | direct (caller dst amount : Nat) :
      TransferRoute s caller .transfer caller dst amount []
  | finite (caller src dst amount : Nat)
      (enough : amount ≤ s.loadSlot (allowanceSlot src caller))
      (finite : s.loadSlot (allowanceSlot src caller) < wordLimit - 1) :
      TransferRoute s caller .transferFrom src dst amount
        [(allowanceSlot src caller, s.loadSlot (allowanceSlot src caller) - amount)]
  | unlimited (caller src dst amount : Nat)
      (maximal : s.loadSlot (allowanceSlot src caller) = wordLimit - 1) :
      TransferRoute s caller .transferFrom src dst amount []
  | authorized (caller src dst amount nonce : Nat) (auth : Authorization s src nonce) :
      TransferRoute s caller .transferWithAuthorization src dst amount [consumeAuthorization s src nonce]
  | received (src dst amount nonce : Nat) (auth : Authorization s src nonce) :
      TransferRoute s dst .receiveWithAuthorization src dst amount [consumeAuthorization s src nonce]

theorem TransferRoute.kind {s caller sel src dst amount aux}
    (route : TransferRoute s caller sel src dst amount aux) :
    sel = .transfer ∨ sel = .transferFrom ∨
      sel = .transferWithAuthorization ∨ sel = .receiveWithAuthorization := by
  cases route <;> simp

/-- Decoded, committed REP write groups. A trusted source adapter identifies
the taken branch and its tested operands, and supplies the auxiliary word
writes in execution order. Checked layout and update lemmas interpret the
core writes. No balance list, Call edge, or post-supply equality is supplied. -/
inductive Returned (A : Nat → Prop) (s : State) (owner : Nat) : Nat → Selector → Nat → State → Prop where
  | mint (dst amount : Nat) (post : State)
      (endpoint : dst ≠ 0) (dstFit : dst < 2^160) (seen : A dst)
      (checked : s.loadSlot circulating.slot + amount ≤ s.loadSlot theoretical.slot)
      (actual : UpdateRun s 0 dst amount post) :
      Returned A s owner owner .mint amount post
  | burn (burnSite : BurnSite) (src amount : Nat) (post : State)
      (endpoint : src ≠ 0) (srcFit : src < 2^160) (seen : A src)
      (debit : amount ≤ s.loadSlot (balanceSlot src))
      (mid : State) (actual : UpdateRun s src 0 amount mid)
      (checked : amount ≤ mid.loadSlot theoretical.slot)
      (writes : post.storage =
        (mid.storeSlot theoretical.slot (mid.loadSlot theoretical.slot - amount)).storage) :
      Returned A s owner owner .burn amount post
  | transfer (caller : Nat) (sel : Selector) (src dst amount : Nat) (post : State)
      (aux : List Edit) (route : TransferRoute s caller sel src dst amount aux) (frame : TokenFrame A aux)
      (srcLive : src ≠ 0) (dstLive : dst ≠ 0) (srcFit : src < 2^160) (dstFit : dst < 2^160) (S : A src) (D : A dst)
      (debit : amount ≤ (applyWrites s aux).loadSlot (balanceSlot src))
      (actual : UpdateRun (applyWrites s aux) src dst amount post) :
      Returned A s owner caller sel amount post
  | frame (caller : Nat) (sel : Selector) (post : State)
      (route : sel ∈ framingSelectors) (aux : List Edit) (clear : TokenFrame A aux)
      (writes : post.storage = (applyWrites s aux).storage) :
      Returned A s owner caller sel 0 post

theorem returnedCall {A s owner caller sel v post b}
    (step : Returned A s owner caller sel v post)
    (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b ≤ s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot < R) :
    ∃ b', Call (token s b) (some sel) v (token post b') ∧ Books A post b' ∧
      Route (some sel) ∧ (sel = .mint ∨ sel = .burn → caller = owner) := by
  cases step with
  | mint dst _ post nz dstFit seen checked actual =>
    rw [book.issued] at checked
    have result := mintedBooks A s b dst v sep seen nz book (lt_of_le_of_lt checked fit)
    have amountFit : v < R := lt_of_le_of_lt (Nat.le_trans (Nat.le_add_left _ _) checked) fit
    have writes := updateStorage actual (by decide) dstFit amountFit result.1 result.2.1
    have books := result.2.2.1.ofStorageEq writes
    have cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot := by
      simpa only [State.loadSlot, writes] using! result.2.2.2
    have credit := modWord (balance dst b + v)
      (lt_of_le_of_lt (Nat.le_trans (Nat.add_le_add_right (balanceLE dst b) v) checked) fit)
    exact ⟨_, by simpa [token, book.issued, books.issued, cap, mint, credit] using
      (Call.mint (s := token s b) (a := dst) (v := v) nz (by simpa [token, book.issued] using checked)),
      books, .splitIteration, fun _ => rfl⟩
  | burn burnSite src _ post nz srcFit seen debit mid actual checked writes =>
    have enough : v ≤ balance src b := book.balances src seen ▸ debit
    have result := burnedBooks A s b src v sep seen nz book enough (lt_of_le_of_lt solvent fit)
    have amountFit := lt_of_le_of_lt (Nat.le_trans (Nat.le_trans enough (balanceLE src b)) solvent) fit
    have effect := updateStorage actual srcFit (by decide) amountFit result.1 result.2.1
    have middleCap : mid.loadSlot theoretical.slot = s.loadSlot theoretical.slot := by
      simpa only [State.loadSlot, effect] using! result.2.2.2
    rw [middleCap] at checked writes
    have sourceBooks := result.2.2.1.ofStorageEq effect
    let moved := mid
    let withCap := moved.storeSlot theoretical.slot (s.loadSlot theoretical.slot - v)
    have mapped : Books A withCap (setBalance src (balance src b - v) b) :=
      ⟨fun a ha => (loadUnchanged _ _ _ _ (Ne.symm (sep.theoretical a ha))).trans (sourceBooks.balances a ha),
        (loadUnchanged _ _ _ _ (by decide)).trans sourceBooks.issued⟩
    have books := mapped.ofStorageEq writes
    have cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot - v := by
      simpa only [State.loadSlot, writes] using loadChanged moved theoretical.slot _
        (lt_of_le_of_lt (Nat.sub_le _ _) fit)
    have cover := Nat.le_trans enough (balanceLE src b)
    have wrap : (wordLimit + total b - v) % wordLimit = total b - v := by
      have below : total b - v < wordLimit := lt_of_le_of_lt (Nat.le_trans (Nat.sub_le _ _) solvent) fit
      rw [show wordLimit + total b - v = total b - v + wordLimit by omega,
        Nat.add_mod_right, Nat.mod_eq_of_lt below]
    exact ⟨_, by simpa [token, book.issued, books.issued, cap, burn _ _ _ enough, wrap] using
      (Call.burn (s := token s b) (a := src) (v := v) nz enough checked),
      books, .burn burnSite, fun _ => rfl⟩
  | transfer _ _ src dst _ post aux route clear nz nd srcFit dstFit S D debit actual =>
    obtain ⟨framed, same⟩ := tokenFrame clear book
    have enough : v ≤ balance src b := framed.balances src S ▸ debit
    have result := transferredBooks A (applyWrites s aux) b src dst v sep S D nz nd framed enough (lt_of_le_of_lt solvent fit)
    have amountFit := lt_of_le_of_lt (Nat.le_trans (Nat.le_trans enough (balanceLE src b)) solvent) fit
    have writes := updateStorage actual srcFit dstFit amountFit result.1 result.2.1
    have cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot := by
      simpa only [State.loadSlot, writes] using! result.2.2.2.trans same
    exact transferResult book (result.2.2.1.ofStorageEq writes) enough nz nd cap
      (lt_of_le_of_lt solvent fit) route.kind
  | frame _ _ post route aux clear writes =>
    obtain ⟨books, same⟩ := tokenFrame clear book
    exact frameResult book (books.ofStorageEq writes) (by simpa only [State.loadSlot, writes] using same) route

end Inv39.CommittedWrites
