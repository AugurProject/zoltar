import Inv08IntegralCall
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.Preview
/-- Function-table key of the generated `_preview(uint48)`. -/
def key := "__internal__preview(uint48)#[SolidCore.Solidity.Ty.uint 48]"
/-- Pattern of the `>=` operator. -/
def ge : Pattern BinaryOp := ⟨.ge,fun | .ge => true | _ => false,by intro v h; cases v <;> simp_all⟩
/-- Pattern of `require(until >= releasedThrough, "Fee time moved backwards")`. -/
def forward := Stmt_requireStmt (Expr_binary ge (Expiry.w48 "until") (Expiry.clean48 (Expiry.refField "releasedThrough")))
  (Option_some (lit "Fee time moved backwards"))
/-- Hoisted temporary that receives the `_expired` result. -/
abbrev tmp := "_sol_hoist_0"
/-- Staged first internal-call argument. -/
abbrev a0 := "_ic_arg_0"
/-- Staged second internal-call argument. -/
abbrev a1 := "_ic_arg_1"
/-- Return variable of the `_expired` call. -/
abbrev er := "_ret__expired_0"
/-- First return variable of the `_integral` call. -/
abbrev ie := "_ret__integral_0"
/-- Second return variable of the `_integral` call. -/
abbrev ir := "_ret__integral_1"
/-- Pattern of an internal call to `key` with arguments `args` whose results are captured into `targets`. -/
def callCaptured (key : String) (targets args : List String) :=
  let ts := seq (targets.map lit)
  Stmt_captureReturn ts (Stmt_internalCall ts (lit key) (seq (args.map varP)))
/-- Pattern of the hoisted `_expired(until)` call. -/
def find := block [Expiry.typed a0 (Expiry.w48 "until"),decl er Option_none,callCaptured Expiry.key [er] [a0],assign tmp (varP er)]
/-- Pattern of the declarations staged before the `_integral(until, expiredId)` call. -/
def initAmounts := [decl "ethIntegralNumerator" Option_none,decl "repIntegralNumerator" Option_none,
  Expiry.typed a0 (Expiry.w48 "until"),Expiry.typed a1 (Expiry.w48 "expiredId"),decl ie Option_none,decl ir Option_none]
/-- Pattern of the copies of the `_integral` results into the integral locals. -/
def copyAmounts := [assign "ethIntegralNumerator" (varP ie),assign "repIntegralNumerator" (varP ir)]
/-- Pattern of the `_preview` return statement. -/
def out := Stmt_returnValues ReleaseQuote.expected
/-- Statements of the `_preview` body, in source order. -/
def steps := [forward,decl tmp Option_none,find,assign "expiredId" (Expiry.w48 tmp)] ++ initAmounts ++
  [callCaptured Integral.key [ie,ir] [a0,a1]] ++ copyAmounts ++ [out]
/-- Pattern of the generated `_preview` body. -/
def body := block [assign "until" (Expiry.w48 "until"),Stmt_skip,Stmt_skip,Stmt_skip,block steps]
theorem link : Inv32Library.LinkAt model.core.table key [.word "until"] [.word "ethAmount",.word "repAmount",.word "expiredId"] body.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some body).sound _ (by native_decide))

/-- Expiry ID `_expired` selects at time `tm` in state `s`. -/
def q (s : State) (tm : Nat) := Expiry.fromState s tm
/-- Integral numerator of the asset at time `tm`, computed from the selected expiry record. -/
def value (s : State) (tm : Nat) (eth : Bool) := Integral.numerator s tm (q s tm) eth
/-- Whole units of the asset `_preview` returns at time `tm`: the integral above the cursor, divided by `rewardDuration`. -/
def payout (s : State) (tm : Nat) (eth : Bool) := (value s tm eth-stored s (cursorField eth))/stored s .duration
/-- Conditions under which `_preview` at time `tm` succeeds in state `s`. -/
structure Ready (s : State) (tm : Nat) : Prop where
  /-- The quote time fits in `uint48`. -/
  time : tm<2^48
  /-- The quote time is not before `releasedThrough`. -/
  forward : stored s .through ≤ tm
  /-- The settled expiry ID does not exceed `lastExpiryId`. -/
  ordered : stored s .settled ≤ stored s .latest
  /-- The settled record is the zero sentinel or ended by `tm`. -/
  settled : stored s .settled=0 ∨ Expiry.endsAt s (stored s .settled)≤tm
  /-- Record ends are nondecreasing over IDs `1..lastExpiryId`. -/
  sorted : ∀ i j, 0<i → i≤j → j≤stored s .latest → Expiry.endsAt s i≤Expiry.endsAt s j
  /-- The selected record's rates do not exceed the latest record's. -/
  rateOrder : Integral.RateOrder s (q s tm)
  /-- Each integral numerator fits in a word. -/
  fits : ∀ eth, value s tm eth<Inv32Division.R
  /-- Each cursor does not exceed its integral numerator. -/
  cursors : ∀ eth, stored s (cursorField eth)≤value s tm eth
  /-- `rewardDuration` is positive. -/
  duration : 0<stored s .duration
theorem Ready.qFit (h : Ready s tm) : q s tm<2^48 :=
  lt_of_le_of_lt (Expiry.selectedBoundary _ _ _ _ h.ordered h.settled (Expiry.latestFits _) h.sorted).2.1 (Expiry.latestFits _)

end Inv08.Preview
