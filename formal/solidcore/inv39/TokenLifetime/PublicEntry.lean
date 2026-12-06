import CurrentApproval
import Inv39BurnRejected
import Inv39Denial
import Inv39Public
import Inv39DelegateSuccess
import Inv39SignedEntry
import Inv39PublicReads

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv39.TokenLifetime.PublicEntry

/-- Typed source-model entry data, without an execution result or postcondition.
The immutable identity and ABI context are checked against the entry. -/
inductive Entry (s : State) : String → Context → List Source.Value → Type where
  | mint (caller self addr v owner : Nat) (cf : caller<R) (of : owner<R)
      (stored : s.immutable? "zoltar"=some (.word owner)) (af : addr<2^160) (vf : v<R) :
      Entry s "mint" (Child.callContext caller self) [.word addr,.word v]
  | burn (caller self addr v owner : Nat) (cf : caller<R) (of : owner<R)
      (stored : s.immutable? "zoltar"=some (.word owner)) (af : addr<2^160) (vf : v<R) :
      Entry s "burn" (Child.callContext caller self) [.word addr,.word v]
  | approve (caller self sp v : Nat) (cf : caller<2^160) (sf : sp<2^160) (vf : v<R) :
      Entry s "approve" (Child.callContext caller self) [.word sp,.word v]
  | transfer (caller self dst v : Nat) (cf : caller < 2^160) (df : dst < 2^160) (vf : v < R) :
      Entry s "transfer" (Child.callContext caller self) [.word dst, .word v]
  | transferFrom (caller self src dst v : Nat) (cf : caller < 2^160)
      (sf : src < 2^160) (df : dst < 2^160) (vf : v < R) (af : s.loadSlot (Allowance.slot src caller) < R) :
      Entry s "transferFrom" (Child.callContext caller self) [.word src, .word dst, .word v]
  | payment (receive_ : Bool) (p : Auth.Payment) (widths : Auth.Widths p)
      (wf : StorageMap.WF s.storage) (tf : StorageMap.WF s.transient) :
      Entry s (Auth.publicName receive_) c (Auth.signedArgs p)
  | permit (o sp v deadline vv rr ss : Nat) (ow : o < 2^160) (sw : sp < 2^160)
      (vf : v < R) (df : deadline < R) (byte : vv < 256)
      (wf : StorageMap.WF s.storage) (tf : StorageMap.WF s.transient) :
      Entry s "permit" c (Auth.permitArgs o sp v deadline vv rr ss)
  | cancel (o nonce v rr ss : Nat) (wf : StorageMap.WF s.storage) (tf : StorageMap.WF s.transient) :
      Entry s "cancelAuthorization" c (Auth.cancelArgs o nonce v rr ss)
  | view (view : n ∈ Coverage.views) : Entry s n c args
  | init (caller self uid cap rep : Nat) :
      Entry s "initialize" (Child.callContext caller self) [.word uid,.word cap,.word rep]

def endpoints {s n c args} : Entry s n c args → List Nat
  | .mint _ _ a .. | .burn _ _ a .. => [a]
  | .transfer caller _ dst .. => [caller, dst]
  | .transferFrom _ _ src dst .. => [src, dst]
  | .payment _ p .. => [p.from_, p.to_]
  | _ => []

def change {s n c args} : Entry s n c args → Change
  | .mint _ _ _ v .. => .mint v
  | .burn _ _ _ v .. => .burn v
  | _ => .unchanged

def ledger {s n c args} (b : Balances) : Entry s n c args → Balances
  | .mint _ _ a v .. => setBalance a (balance a b+v) b
  | .burn _ _ a v .. => setBalance a (balance a b-v) b
  | .transfer caller _ dst v .. => move caller dst v b
  | .transferFrom _ _ src dst v .. => move src dst v b
  | .payment _ p .. => move p.from_ p.to_ p.value b
  | _ => b

def Separate (A : Nat → Prop) {s n c args} : Entry s n c args → Prop
  | .approve caller _ sp .. => CurrentApproval.Separate A caller sp
  | .transferFrom caller _ src .. =>
    s.loadSlot (Allowance.slot src caller) < R - 1 → Allowance.Separate A src caller
  | .payment _ p .. => Auth.Separate A (Auth.flagSlot p.from_ p.nonce)
  | .permit o sp .. => Auth.Separate A (Auth.nonceSlot o) ∧ Allowance.Separate A o sp
  | .cancel o nonce .. => Auth.Separate A (Auth.flagSlot o nonce)
  | _ => True

def observed (s : State) : Supply := ⟨s.loadSlot theoretical.slot, s.loadSlot circulating.slot⟩

private theorem unchanged {s post : State} {A : Nat → Prop} {b next : Balances}
    (book : Books A s b) (books : Books A post next)
    (totalEq : total next = total b)
    (cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot)
    (fit : s.loadSlot theoretical.slot < R) :
    Books A post next ∧ Change.unchanged.apply (observed s) = some (observed post) ∧
      post.loadSlot theoretical.slot < R :=
  ⟨books, by simp only [Change.apply, observed, cap, book.issued, books.issued, totalEq], cap ▸ fit⟩

theorem successful {s n c args post out A b} (entry : Entry s n c args)
    (seen : ∀ a ∈ endpoints entry, A a) (apart : Separate A entry)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name n) c s args = some (.returned post out))
    (nonInit : n ≠ "initialize") (noValue : c.value = 0)
    (fields : c.storageFields = model.core.context.storageFields)
    (events : c.eventDecls = model.core.context.eventDecls)
    (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b ≤ s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot < R) :
    Books A post (ledger b entry) ∧ (change entry).apply (observed s) = some (observed post) ∧
      post.loadSlot theoretical.slot < R := by
  cases entry with
  | mint caller self addr v owner callerFit ownerFit stored valid valueFit =>
    have tracked := seen addr (by simp [endpoints])
    have same : caller=owner := by
      by_contra h
      have failed := Child.wrongCaller .mint s caller self addr v owner valueFit callerFit ownerFit h stored
      change TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "mint") _ _ _ = _ at failed
      rw [actual] at failed; cases failed
    have auth : s.immutable? "zoltar"=some (.word caller) := same ▸ stored
    have allowed : total b+v≤s.loadSlot theoretical.slot := by
      by_contra! high
      have over : s.loadSlot theoretical.slot<s.loadSlot circulating.slot+v := by simpa only [book.issued] using high
      have issuedFit := lt_of_le_of_lt solvent fit
      obtain ⟨err,failed⟩ := Child.aboveCap s caller self addr v callerFit auth valueFit (book.issued ▸ issuedFit) fit over
      rw [actual] at failed; cases failed
    have nz : addr≠0 := by
      intro h; subst addr
      have failed := Child.zeroAddressRejected .mint s caller self v callerFit auth valueFit fit (fun _ => book.issued ▸ allowed)
      change TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "mint") _ _ _ = _ at failed
      rw [actual] at failed; cases failed
    obtain ⟨s',ev,books,cap⟩ := Child.publicMint s A b caller self addr v callerFit auth valid nz tracked sep book allowed fit
    rw [actual] at ev; cases ev
    refine ⟨books,?_,cap ▸ fit⟩
    simp only [change,Change.apply,observed,book.issued,allowed,ite_true,cap,books.issued,mint]
  | burn caller self addr v owner callerFit ownerFit stored valid valueFit =>
    have tracked := seen addr (by simp [endpoints])
    have same : caller=owner := by
      by_contra h
      have failed := Child.wrongCaller .burn s caller self addr v owner valueFit callerFit ownerFit h stored
      change TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") _ _ _ = _ at failed
      rw [actual] at failed; cases failed
    have auth : s.immutable? "zoltar"=some (.word caller) := same ▸ stored
    have nz : addr≠0 := by
      intro h; subst addr
      have failed := Child.zeroAddressRejected .burn s caller self v callerFit auth valueFit fit (by intro x; cases x)
      change TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") _ _ _ = _ at failed
      rw [actual] at failed; cases failed
    have enough : v≤balance addr b := by
      by_contra! low
      have failed := Child.underfundedBurn s caller self addr v callerFit auth valid nz valueFit
        (by simpa only [book.balances addr tracked] using low)
      rw [actual] at failed; cases failed
    obtain ⟨s',ev,books,cap⟩ := Child.publicBurn s A b caller self addr v callerFit auth valid nz tracked sep book enough solvent fit
    rw [actual] at ev; cases ev
    have cover := le_trans enough (balanceLE addr b)
    refine ⟨books,?_,cap ▸ lt_of_le_of_lt (Nat.sub_le _ _) fit⟩
    simp only [change,Change.apply,observed,book.issued,cover,ite_true,cap,books.issued,burn _ _ _ enough]
  | approve caller self spender v cw sw vf =>
    have changed := CurrentApproval.actualApproval s post caller self spender v out cw sw vf actual
    let afterWrite := s.storeSlot (Allowance.slot caller spender) v
    have clean : Books A afterWrite b :=
      ⟨writeOutsideBalances _ _ _ _ _ _ book.balances apart.balances,
        (loadUnchanged _ _ _ _ apart.issued).trans book.issued⟩
    have books := clean.ofStorageEq changed
    have cap : post.loadSlot theoretical.slot = s.loadSlot theoretical.slot := by
      simpa only [State.loadSlot, changed] using loadUnchanged s _ v _ apart.ceiling
    exact ⟨books, by simp only [change, Change.apply, observed, books.issued, book.issued, cap], cap ▸ fit⟩
  | transfer caller self dst v cf df vf =>
    have accepts (err) (bad : Transfer.Rejection s caller dst v err) : False := by
      have denied := Transfer.transferRejected s caller dst v self cf df vf err bad
      rw [actual] at denied
      cases denied
    have sn : caller ≠ 0 := fun zero => accepts _ (.zero (.inl zero))
    have dn : dst ≠ 0 := fun zero => accepts _ (.zero (.inr ⟨rfl, zero⟩))
    have S := seen caller (by simp [endpoints])
    have D := seen dst (by simp [endpoints])
    have funded : v ≤ balance caller b := by
      by_contra! low
      exact accepts _ (.low sn dn (by simpa only [book.balances caller S] using low))
    obtain ⟨q, run, moved, cap⟩ := Transfer.publicTransfer s A b caller dst v self cf df sn dn S D
      sep book funded (lt_of_le_of_lt solvent fit)
    rw [actual] at run
    cases run
    exact unchanged book moved (movePreserves _ _ _ _ funded) cap fit
  | transferFrom caller self src dst v cf sf df vf af =>
    obtain ⟨funded, moved, cap⟩ := Allowance.actualTransferFrom s post A b src dst caller self v out
      sf df cf vf (seen src (by simp [endpoints])) (seen dst (by simp [endpoints])) af apart
      sep book (lt_of_le_of_lt solvent fit) actual
    exact unchanged book moved (movePreserves _ _ _ _ funded) cap fit
  | payment receive_ p widths wf tf =>
    have moved := Auth.actualPayment receive_ c s post p out A b widths wf tf noValue
      (seen p.from_ (by simp [endpoints])) (seen p.to_ (by simp [endpoints])) sep apart
      book (lt_of_le_of_lt solvent fit) fields events actual
    exact unchanged book moved.books (movePreserves _ _ _ _ moved.funded) moved.cap fit
  | permit o sp v deadline vv rr ss ow sw vf df byte wf tf =>
    obtain ⟨kept, cap⟩ := Auth.permittedBooks c s post A b o sp v deadline vv rr ss out
      book apart.1 apart.2 ow sw vf df byte wf tf noValue fields events actual
    exact unchanged book kept rfl cap fit
  | cancel o nonce v rr ss wf tf =>
    obtain ⟨kept, cap⟩ := Auth.cancelledBooks c s post A b o nonce v rr ss out book apart wf tf noValue actual
    exact unchanged book kept rfl cap fit
  | view view =>
    have storage := ReadEvidence.publicReadStorage 50000 s post c n args out view actual
    exact unchanged book (book.ofStorageEq storage) rfl (by simp only [State.loadSlot, storage]) fit
  | init => exact False.elim (nonInit rfl)

end Inv39.TokenLifetime.PublicEntry
