import Inv08MainPreviewFind
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPreview

theorem durationWord (s : State) (base : Nat) : durationAt s base<R := Nat.mod_lt _ (by decide)
theorem cursorWord (s : State) (base : Nat) : cursorAt s base<R := Nat.mod_lt _ (by decide)

theorem quoteEval (c : Context) (r : Runtime) (now old duration : Nat)
    (word : now<R) (ordered : old≤now) (dWord : duration<R) (dp : 0<duration)
    (N : r.lookupLocal? ie=some (.word now)) (C : r.lookupLocal? cursor=some (.word old))
    (D : r.lookupLocal? dur=some (.word duration)) :
    Inv40.Reads c r quote.value ((now-old)/duration) := by
  have sub := ReleaseQuote.binary (localReads c r ie now N) (localReads c r cursor old C)
    .sub (by intro h;cases h) (by intro h;cases h)
    (Inv32QuoteExpr.subWord c.checked _ _ word (lt_of_le_of_lt ordered word) ordered)
  have fits := lt_of_le_of_lt (Nat.sub_le now old) word
  have div := ReleaseQuote.binary sub (localReads c r dur duration D) .div
    (by intro h;cases h) (by intro h;cases h) (Inv32Eval.divideWords c.checked _ _ fits dWord dp)
  exact ReleaseQuote.readClean div (lt_of_le_of_lt (Nat.div_le_self (now-old) duration) fits)

end Inv08.MainPreview
