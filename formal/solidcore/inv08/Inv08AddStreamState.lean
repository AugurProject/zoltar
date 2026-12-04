import Inv08FundingTransition
import Inv08Authority
open SolidCore.Solidity.Source
namespace Inv08.AddStream
open FundingHistory ExpiryStorage
/-- State after `outstandingEth` grows by the funded collateral amount. -/
def withEth (s : State) (f : Funding) := s.storeFieldWord Field.ethOut.field (stored s .ethOut + f.eth)
/-- State after both outstanding balances grow by the funded amounts. -/
def withOutstanding (s : State) (f : Funding) := (withEth s f).storeFieldWord Field.repOut.field (stored s .repOut + f.rep)
/-- Expiry ID the funding writes: `lastExpiryId`, plus one unless the previous record already ends at `f.time + rewardDuration`. -/
def nextId (s : State) (f : Funding) (previous : Record) :=
  stored s .latest + (if previous.endAt=f.time+stored s .duration then 0 else 1)
/-- State after the outstanding updates and the `lastExpiryId` increment, when the funding opens a new record. -/
def withId (s : State) (f : Funding) (previous : Record) :=
  if previous.endAt=f.time+stored s .duration then withOutstanding s f
  else (withOutstanding s f).storeFieldWord Field.latest.field (nextId s f previous)
/-- State after the updated cumulative record is stored at `expiries[nextId]`. -/
def withRecord (s : State) (f : Funding) (previous : Record) :=
  install (withId s f previous) (mappingStorageSlot 7 (nextId s f previous)) (add (stored s .duration) previous f)
/-- State after the collateral cursor grows by amount × funding time. -/
def withEthCursor (s : State) (f : Funding) (previous : Record) :=
  (withRecord s f previous).storeFieldWord Field.ethCursor.field (stored s .ethCursor + f.eth*f.time)
/-- Final `_addStream` state, after the REP cursor grows by amount × funding time. -/
def post (s : State) (f : Funding) (previous : Record) :=
  (withEthCursor s f previous).storeFieldWord Field.repCursor.field (stored s .repCursor + f.rep*f.time)
/-- Field separation facts at the write boundaries of the generated funding body. -/
structure StageReads (s : State) (f : Funding) (previous : Record) : Prop where
  /-- Raising `outstandingEth` leaves `outstandingRep` unchanged. -/
  repOutstanding : stored (withEth s f) .repOut = stored s .repOut
  /-- `releasedThrough` still equals the funding time after the outstanding updates. -/
  through : stored (withOutstanding s f) .through = f.time
  /-- The outstanding updates leave `rewardDuration` unchanged. -/
  duration : stored (withOutstanding s f) .duration = stored s .duration
  /-- The outstanding updates leave `lastExpiryId` unchanged. -/
  latest : stored (withOutstanding s f) .latest = stored s .latest
  /-- The record at the old `lastExpiryId` still reads as `previous` after the outstanding updates. -/
  previousTuple : tuple (withOutstanding s f) (mappingStorageSlot 7 (stored s .latest)) = .tuple previous.words
  /-- After the ID update, `lastExpiryId` holds `nextId`. -/
  finalId : stored (withId s f previous) .latest = nextId s f previous
  /-- Storing the record leaves `releasedThrough` at the funding time. -/
  mappedThrough : stored (withRecord s f previous) .through = f.time
  /-- Storing the record leaves the collateral cursor unchanged. -/
  mappedEthCursor : stored (withRecord s f previous) .ethCursor = stored s .ethCursor
  /-- Updating the collateral cursor leaves `releasedThrough` at the funding time. -/
  ethThrough : stored (withEthCursor s f previous) .through = f.time
  /-- Updating the collateral cursor leaves the REP cursor unchanged. -/
  ethRepCursor : stored (withEthCursor s f previous) .repCursor = stored s .repCursor

end Inv08.AddStream
