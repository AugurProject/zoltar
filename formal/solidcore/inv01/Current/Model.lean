import Lean

namespace Inv01.Current

/-- Largest value that fits in the Solidity uint256 return word. -/
def wordMax : Nat := 115792089237316195423570985008687907853269984665640564039457584007913129639935
/-- Basis-point denominator used for the margin and health multipliers. -/
def bps : Nat := 10000
/-- Fixed-point price denominator used by the forward and inverse quotes. -/
def scale : Nat := 1000000000000000000

/-- Ceiling quotient for a positive denominator. -/
def ceilDiv (n d : Nat) : Nat := n / d + if n % d = 0 then 0 else 1

/-- Project a natural-number result into the uint256 return domain. -/
def checked (n : Nat) : Option Nat := if n ≤ wordMax then some n else none

/-- Floor a full-precision product divided by a positive denominator and check the result. -/
def down (x y d : Nat) : Option Nat :=
  if d = 0 then none else checked (x * y / d)

/-- Round a full-precision product up after division and check the result. -/
def up (x y d : Nat) : Option Nat :=
  if d = 0 then none else checked (ceilDiv (x * y) d)

/-- Compute required REP by rounding up the price, margin, and health adjustments in order. -/
def requiredRep (k p m h : Nat) : Option Nat := do
  if h < bps ∨ p = 0 then none else
    let base ← up k p scale
    let base ← up base m bps
    up base h bps

/-- Invert the forward quote’s margin and price steps with two checked floor divisions. -/
def repBackedAmountAt (b a r m divisor : Nat) : Option Nat := do
  let base ← down r b m
  down base a divisor

/-- Return the highest backed price, using the word maximum for zero commitment. -/
def maximumHealthyPriceAt (b a r k m : Nat) : Option Nat :=
  if k = 0 then some wordMax else repBackedAmountAt b a r m k

/-- Apply the health discount to backing before computing the maximum healthy price. -/
def targetBoundaryAt (b a r k m h : Nat) : Option Nat := do
  let adjusted ← down r b h
  maximumHealthyPriceAt b a adjusted k m

/-- Inverse quote with the protocol basis-point and fixed-point price denominators. -/
def targetBoundary := targetBoundaryAt bps scale

end Inv01.Current
