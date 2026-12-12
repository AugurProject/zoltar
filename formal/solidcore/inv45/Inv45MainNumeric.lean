import Inv45Interpolation
import Inv45Expressions
import Inv03Expressions
import Inv08ReleaseQuote
import Inv08GenericReads

open SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainNumeric

def product (d n k : Nat) := (d%n)*k
def offset (d n k : Nat) := (d/n)*k+product d n k/n

theorem decomposition (d n k : Nat) (positive : 0<n) :
    offset d n k=Scale.quotient d n k ∧ product d n k%n=k*d%n := by
  have split : k*d=n*(d/n*k)+product d n k := by
    conv_lhs => rw [← Nat.div_add_mod d n]
    unfold product
    ring
  unfold Scale.quotient offset
  rw [split,Nat.mul_add_div positive,Nat.mul_add_mod]
  simp

theorem bounds (d n k : Nat) (word : d<R) (ticks : n<2^120)
    (positive : 0<n) (valid : k≤n) :
    product d n k<2^240 ∧ offset d n k≤d ∧ (d/n)*k<R ∧ product d n k/n<R ∧ offset d n k<R := by
  have p : product d n k<2^240 := by
    unfold product
    have rem := Nat.mod_lt d positive
    calc (d%n)*k ≤ (d%n)*2^120 := Nat.mul_le_mul_left _ (valid.trans ticks.le)
         _ < 2^120*2^120 := Nat.mul_lt_mul_of_pos_right (rem.trans ticks) (by decide)
         _ = 2^240 := by decide
  have bound : Scale.quotient d n k≤d := by
    unfold Scale.quotient
    exact (Nat.div_le_div_right (Nat.mul_le_mul_right d valid)).trans (by
      rw [Nat.mul_comm,Nat.mul_div_cancel _ positive])
  rw [← (decomposition d n k positive).1] at bound
  exact ⟨p,bound,lt_of_le_of_lt (Nat.le_trans (Nat.le_add_right _ _) bound) word,
    lt_of_le_of_lt (Nat.le_trans (Nat.le_add_left _ _) bound) word,lt_of_le_of_lt bound word⟩

def clean (e : Expr) := Expr.castOp .uintCleanup 256 e
def twice (e : Expr) := clean (clean e)
def wordVar (name : String) := clean (.var name)
def op (operation : BinaryOp) (a b : Expr) := twice (.binary operation a b)
def productExpr := op .mul (op .mod (wordVar "diffU") (wordVar "numTicks")) (wordVar "payout")
def offsetExpr := op .add (op .mul (op .div (wordVar "diffU") (wordVar "numTicks")) (wordVar "payout"))
  (op .div (wordVar "remainderProduct") (wordVar "numTicks"))

private theorem cleanedTwice {c r e value} (read : Inv40.Reads c r e value) (fit : value<R) :
    Inv40.Reads c r (twice e) value :=
  Inv08.ReleaseQuote.readClean (Inv08.ReleaseQuote.readClean read fit) fit

private theorem readVariable (c : Context) (r : Runtime) (name : String) (value : Nat)
    (fit : value<R) (located : r.lookupLocal? name=some (.word value)) :
    Inv40.Reads c r (wordVar name) value :=
  Inv08.ReleaseQuote.readClean (Inv08.localReads c r name value located) fit

private theorem modWord (c : Bool) (a b : Nat) (A : a<R) (B : b<R) (positive : 0<b) :
    BinaryOp.apply c .mod (.word a) (.word b)=.ok (.word (a%b)) := by
  have norm : SolidCore.Solidity.Shared.norm b=b := Nat.mod_eq_of_lt B
  have word : SolidCore.Solidity.Shared.modWord a b=a%b := by
    have nonzero : (SolidCore.Solidity.Shared.toEvmWord b).val ≠ 0 := by
      intro h
      have hv := congrArg Fin.val h
      change (b%R)%R=0 at hv
      simp [Nat.mod_eq_of_lt B] at hv
      omega
    simp only [SolidCore.Solidity.Shared.modWord,SolidCore.Solidity.Shared.liftEvmBinary,EvmYul.UInt256.mod,
      beq_iff_eq,ite_eq_right nonzero]
    change (((a%R)%R)%((b%R)%R))%R=_
    simp [Nat.mod_eq_of_lt A,Nat.mod_eq_of_lt B,Nat.mod_eq_of_lt (lt_trans (Nat.mod_lt a positive) B)]
  simp [BinaryOp.apply,BinaryOp.applyWord,BinaryOp.preservesFixedBytesWidth,
    Value.forceAbiLazy,checkedMod,Bind.bind,Except.bind,word,norm,Nat.ne_of_gt positive]

private theorem binaryRead {c r a b x y value} (operation : BinaryOp)
    (A : Inv40.Reads c r a x) (B : Inv40.Reads c r b y)
    (notAnd : operation≠.boolAnd) (notOr : operation≠.boolOr)
    (calculation : operation.apply c.checked (.word x) (.word y)=.ok (.word value)) (fit : value<R) :
    Inv40.Reads c r (op operation a b) value :=
  cleanedTwice (Inv08.ReleaseQuote.binary A B operation notAnd notOr calculation) fit

private theorem divideRead {c r a b x y} (A : Inv40.Reads c r a x) (B : Inv40.Reads c r b y)
    (X : x<R) (Y : y<R) (positive : 0<y) : Inv40.Reads c r (op .div a b) (x/y) :=
  binaryRead .div A B (by intro h;cases h) (by intro h;cases h)
    (Inv32Eval.divideWords _ _ _ X Y positive) (lt_of_le_of_lt (Nat.div_le_self ..) X)

theorem productRead (c : Context) (r : Runtime) (d n k : Nat)
    (word : d<R) (ticks : n<2^120) (positive : 0<n) (valid : k≤n)
    (D : r.lookupLocal? "diffU"=some (.word d))
    (N : r.lookupLocal? "numTicks"=some (.word n))
    (K : r.lookupLocal? "payout"=some (.word k)) :
    Inv40.Reads c r productExpr (product d n k) := by
  have nf : n<R := lt_trans ticks (by decide)
  have kf : k<R := lt_of_le_of_lt valid nf
  have remFit : d%n<R := lt_trans (Nat.mod_lt d positive) nf
  have prodFit : product d n k<R := lt_trans (bounds d n k word ticks positive valid).1 (by decide)
  have rem := binaryRead .mod (readVariable c r _ _ word D) (readVariable c r _ _ nf N)
    (by intro h;cases h) (by intro h;cases h) (modWord c.checked d n word nf positive) remFit
  exact binaryRead .mul rem (readVariable c r _ _ kf K) (by intro h;cases h) (by intro h;cases h)
    (Inv03.Expressions.mulWord c.checked _ _ remFit kf prodFit) prodFit

theorem offsetRead (c : Context) (r : Runtime) (d n k : Nat)
    (word : d<R) (ticks : n<2^120) (positive : 0<n) (valid : k≤n)
    (D : r.lookupLocal? "diffU"=some (.word d))
    (N : r.lookupLocal? "numTicks"=some (.word n))
    (K : r.lookupLocal? "payout"=some (.word k))
    (P : r.lookupLocal? "remainderProduct"=some (.word (product d n k))) :
    Inv40.Reads c r offsetExpr (Scale.quotient d n k) := by
  obtain ⟨prod240,_,termFit,_,sumFit⟩ := bounds d n k word ticks positive valid
  have nf : n<R := lt_trans ticks (by decide)
  have kf : k<R := lt_of_le_of_lt valid nf
  have prodFit : product d n k<R := lt_trans prod240 (by decide)
  have whole := divideRead (readVariable c r _ _ word D) (readVariable c r _ _ nf N) word nf positive
  have head := binaryRead .mul whole (readVariable c r _ _ kf K) (by intro h;cases h) (by intro h;cases h)
    (Inv03.Expressions.mulWord c.checked _ _ (lt_of_le_of_lt (Nat.div_le_self ..) word) kf termFit) termFit
  have tail := divideRead (readVariable c r _ _ prodFit P) (readVariable c r _ _ nf N) prodFit nf positive
  have result := binaryRead .add head tail (by intro h;cases h) (by intro h;cases h)
    (Inv40.addWords c.checked _ _ sumFit) sumFit
  rw [← (decomposition d n k positive).1]
  exact result

theorem remainderRead (c : Context) (r : Runtime) (p n : Nat) (P : p<R) (N : n<R) (positive : 0<n)
    (productHere : r.lookupLocal? "remainderProduct"=some (.word p))
    (ticksHere : r.lookupLocal? "numTicks"=some (.word n)) :
    Inv40.Reads c r (op .mod (wordVar "remainderProduct") (wordVar "numTicks")) (p%n) :=
  binaryRead .mod (readVariable c r _ _ P productHere) (readVariable c r _ _ N ticksHere)
    (by intro h;cases h) (by intro h;cases h) (modWord c.checked p n P N positive)
    (lt_trans (Nat.mod_lt p positive) N)

end Inv45.MainNumeric
