import Inv45MainClassifierShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainClassifier
theorem shrValue (check : Bool) (x b : Nat) (X : x<R) (B : b<R) (short : b<256) :
    BinaryOp.apply check .shr (.word x) (.word b)=.ok (.word (x >>> b)) := by
  have small : x >>> b < R := lt_of_le_of_lt (Nat.shiftRight_le x b) X
  have h : Shared.shrWord b x=x >>> b := by
    unfold Shared.shrWord Shared.ofEvmWord EvmYul.UInt256.shiftRight
    rw [Signed.evm x X,Signed.evm b B]
    have test : ¬ (EvmYul.UInt256.mk ⟨b,B⟩).val≥256 := by change ¬ b≥256;omega
    rw [ite_eq_right test]
    change ((x >>> b)%R)%R=x >>> b
    simp [Nat.mod_eq_of_lt small]
  cases check <;> simp [BinaryOp.apply,BinaryOp.applyWord,Value.forceAbiLazy,h,Bind.bind,Except.bind]


theorem cast120Read {c r e x} (read : Inv40.Reads c r (e : Pattern Source.Expr).value x) (word : x<R) :
    Inv40.Reads c r (cast120 e).value (x%2^120) := by
  have casted : uintCast? 120 (.word x)=.ok (.word (x%2^120)) := by
    simp [uintCast?,Value.forceAbiLazy,Value.asStorageWord?,show Shared.norm x=x from Nat.mod_eq_of_lt word,Bind.bind,Except.bind]
  intro fuel enough
  change e.value.orderFuel+1≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
    rw [show (cast120 e).value=Source.Expr.castOp .uintCast 120 e.value from rfl,Expr.evalFuel,read _ (by omega)]
    simp only [Inv08.Authority.bindPure,Inv08.Authority.liftPure,casted]

theorem shrRead {c r e x b} (read : Inv40.Reads c r (e : Pattern Source.Expr).value x) (word : x<R) (bits : b<256) :
    Inv40.Reads c r (shr e (num b)).value (x >>> b) := by
  apply Inv08.ReleaseQuote.binary read (Inv08.Authority.literal c r b (lt_trans bits (by decide))) .shr
    (by intro h;cases h) (by intro h;cases h)
  exact shrValue c.checked x b word (lt_trans bits (by decide)) bits

theorem shiftedFits (x bits : Nat) (word : x<R) : x >>> bits<R := by
  rw [Nat.shiftRight_eq_div_pow]
  exact lt_of_le_of_lt (Nat.div_le_self ..) word

theorem flagRead (c : Context) (r : Runtime) (n k : Nat) (N : n<Answer.radix) (valid : k≤n)
    (input : r.lookupLocal? "answer"=some (.word (Answer.encode n k))) : Inv40.Reads c r flag.value 0 := by
  have A := Answer.fit n k N valid
  have shifted := shrRead (c:=c) (e:=varP "answer") (Inv08.localReads _ _ _ _ input) A (by decide : 255<256)
  rw [Answer.high n k N valid] at shifted
  exact Inv08.ReleaseQuote.binary (Inv08.ReleaseQuote.readClean shifted (by decide)) (Inv08.Authority.literal c r 0 (by decide)) .eq
    (by intro h;cases h) (by intro h;cases h) rfl

theorem firstRead (c : Context) (r : Runtime) (n k : Nat) (N : n<Answer.radix) (valid : k≤n)
    (input : r.lookupLocal? "answer"=some (.word (Answer.encode n k))) : Inv40.Reads c r firstP.value (n-k) := by
  have A := Answer.fit n k N valid
  have shifted := shrRead (c:=c) (e:=varP "answer") (Inv08.localReads _ _ _ _ input) A (by decide : 120<256)
  have W := shiftedFits (Answer.encode n k) 120 A
  have casted := cast120Read (e:=clean (shr (varP "answer") (num 120))) (Inv08.ReleaseQuote.readClean shifted W) W
  have bits := Answer.midpoint n k N valid
  rw [Nat.and_two_pow_sub_one_eq_mod] at bits
  rw [bits] at casted
  exact casted

theorem secondRead (c : Context) (r : Runtime) (n k : Nat) (N : n<Answer.radix) (valid : k≤n)
    (input : r.lookupLocal? "answer"=some (.word (Answer.encode n k))) : Inv40.Reads c r secondP.value k := by
  have A := Answer.fit n k N valid
  have casted := cast120Read (e:=wvar "answer") (MulDiv.wordVar c r _ _ A input) A
  have bits := Answer.low n k N valid
  rw [Nat.and_two_pow_sub_one_eq_mod] at bits
  rw [bits] at casted
  exact casted

theorem ticksRead (c : Context) (r : Runtime) (q n : Nat) (N : n<R)
    (fields : c.storageFields=model.core.storageFields) (look : r.lookupLocal? "questionId"=some (.word q))
    (stored : wordBitRange 96 120 (r.state.loadSlot (Public.questionMemberSlot q 2))=n) :
    Expr.eval c r ticksP.value=pure (.word n,r) := by
  have load : r.loadStorageBasePath c (.field "questions") [.word q,.word 4]=.ok (.word n) := by
    rw [(Public.storageArguments c r q fields).1]
    simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,stored]
  exact Public.uintMemberEval c r q 4 _ _ 256 (by decide) look load (Inv32Guards.cleanupWord c.checked n N)

theorem sumRead (c : Context) (r : Runtime) (n k : Nat) (N : n<R) (valid : k≤n)
    (first : r.lookupLocal? "firstPart"=some (.word (n-k)))
    (second : r.lookupLocal? "secondPart"=some (.word k)) : Inv40.Reads c r sumP.value n := by
  have F : n-k<R := lt_of_le_of_lt (Nat.sub_le ..) N
  have K : k<R := lt_of_le_of_lt valid N
  have a := Inv08.Authority.castBits (Inv08.localReads c r _ _ first) 256 (by decide) (by decide) F
  have b := MulDiv.wordVar c r _ _ K second
  have bound : (n-k)+k<R := by simpa [Nat.sub_add_cancel valid] using N
  have sum := Inv08.ReleaseQuote.binary (Inv08.ReleaseQuote.readClean a F) b .add
    (by intro h;cases h) (by intro h;cases h) (Inv40.addWords c.checked _ _ bound)
  have result := Inv08.Authority.double sum bound
  rw [Nat.sub_add_cancel valid] at result
  exact result

theorem malformedRead (c : Context) (r : Runtime) (n k : Nat) (N : n<R) (positive : 0<n) (valid : k≤n)
    (first : r.lookupLocal? "firstPart"=some (.word (n-k)))
    (second : r.lookupLocal? "secondPart"=some (.word k))
    (ticks : r.lookupLocal? "numTicks"=some (.word n)) : Inv40.Reads c r malformedP.value 0 := by
  have word := MulDiv.wordVar c r _ _ N ticks
  have left := Inv08.ReleaseQuote.binary word (Inv08.Authority.literal c r 0 (by decide)) .eq
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.eqWord c.checked n 0 N (by decide))
  have neq : n≠0 := Nat.ne_of_gt positive
  simp only [ite_eq_right neq] at left
  have right := Inv08.ReleaseQuote.binary (sumRead c r n k N valid first second) word .ne
    (by intro h;cases h) (by intro h;cases h) (by
      change Except.ok (Value.word (boolWord (!wordEq n n)))=Except.ok (Value.word 0)
      simp [wordEq,boolWord])
  have leftP : Inv40.Reads c r (Expr_binary BinaryOp_eq (wvar "numTicks") (num 0)).value 0 := left
  have rightP : Inv40.Reads c r (.binary .ne sumP.value (wvar "numTicks").value) 0 := right
  intro fuel enough
  change 16≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
    change Expr.evalFuel (fuel+1) c r (.binary .boolOr _ _)=_
    rw [Expr.evalFuel,leftP _ (by change 4≤fuel;omega)]
    change (do let (v,z) ← Expr.evalFuel fuel c r (.binary .ne sumP.value (wvar "numTicks").value)
               let w ← liftM v.expectWord
               pure (Value.word (boolWord (wordTruthy w)),z))=_
    rw [rightP _ (by change 11≤fuel;omega)]
    rfl

#print axioms firstRead
#print axioms malformedRead
end Inv45.MainClassifier
