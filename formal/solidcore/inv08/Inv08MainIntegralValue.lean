import Inv08MainIntegralShape
import Inv08GenericReads
import Inv03Expressions
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies Inv32Division
namespace Inv08.MainIntegral
theorem evaluate (c : Context) (r : Runtime) (latest expired weighted t : Nat)
    (ordered : expired ≤ latest) (lWord : latest < R) (tWord : t < R)
    (fits : (latest-expired)*t + weighted < R)
    (liveRate : Inv40.Reads c r latestRate.value latest)
    (oldRate : Inv40.Reads c r expiredRate.value expired)
    (weight : Inv40.Reads c r expiredWeight.value weighted)
    (timestamp : r.lookupLocal? "timestamp" = some (.word t)) :
    Inv40.Reads c r value.value ((latest-expired)*t+weighted) := by
  have eWord := lt_of_le_of_lt ordered lWord
  have diff := ReleaseQuote.binary (ReleaseQuote.readClean liveRate lWord) (ReleaseQuote.readClean oldRate eWord)
    .sub (by intro h; cases h) (by intro h; cases h) (Inv32QuoteExpr.subWord _ _ _ lWord eWord ordered)
  have dWord := lt_of_le_of_lt (Nat.sub_le latest expired) lWord
  have product := lt_of_le_of_lt (Nat.le_add_right _ _) fits
  have wWord := lt_of_le_of_lt (Nat.le_add_left _ _) fits
  have readTime := ReleaseQuote.readClean (localReads c r _ t timestamp) tWord
  have mul := ReleaseQuote.binary (ReleaseQuote.readClean (ReleaseQuote.readClean diff dWord) dWord) readTime
    .mul (by intro h; cases h) (by intro h; cases h) (Inv03.Expressions.mulWord _ _ _ dWord tWord product)
  have add := ReleaseQuote.binary (ReleaseQuote.readClean (ReleaseQuote.readClean mul product) product)
    (ReleaseQuote.readClean weight wWord) .add (by intro h; cases h) (by intro h; cases h) (Inv40.addWords _ _ _ fits)
  exact ReleaseQuote.readClean (ReleaseQuote.readClean add fits) fits

#print axioms evaluate
end Inv08.MainIntegral
