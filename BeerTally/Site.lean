module

public import Examples.IO.AppendLog
public import Examples.IO.Clock
public import PolyFun.PFunctor.Handler.Free
public import Mathlib.Data.List.Dedup

/-!
# The beer tally as a polynomial interface

The only state is the log of glasses poured. `BeerTally.Site` is the interface that pages use:
three questions about the log and one request to add a glass. `BeerTally.site` answers each
with a program over an append-only log and a clock, so the same program runs against a file
and the system clock in the server, and against a list and a deterministic clock in tests.
-/

@[expose] public section

namespace BeerTally

open PFunctor Examples.IO

/-- One glass of beer: who drank it, and when in seconds since the Unix epoch. -/
structure Pour where
  /-- The registered name of the drinker. -/
  who : String
  /-- The time of recording, in seconds since the Unix epoch. -/
  time : Int
  deriving DecidableEq, Repr, Lean.ToJson, Lean.FromJson

/-! ## Views of the log -/

/-- The number of glasses that everyone has recorded. -/
def total (log : List Pour) : Nat := log.length

/-- The number of glasses that `who` has recorded. -/
def count (who : String) (log : List Pour) : Nat := (log.map (·.who)).count who

/-- Each person who has recorded a glass, with their count. -/
def board (log : List Pour) : List (String × Nat) :=
  (log.map (·.who)).dedup.map fun who ↦ (who, count who log)

/-- The times at which `who` recorded a glass, oldest first. -/
def history (who : String) (log : List Pour) : List Int :=
  (log.filter (·.who = who)).map (·.time)

/-! ## The interface and its implementation -/

/-- What a signed-in friend can ask of the site. -/
inductive Ask where
  /-- How many glasses in total? -/
  | total
  /-- How many glasses each? -/
  | board
  /-- When did `who` record each glass? -/
  | history (who : String)
  /-- Record one glass for `who`. -/
  | pour (who : String)

/-- The site's interface. Recording a glass answers with the new total, or with the reason
that the glass was not recorded. -/
def Site : PFunctor where
  A := Ask
  B
    | .total => Nat
    | .board => List (String × Nat)
    | .history _ => List Int
    | .pour _ => Except String Nat

/-- The effects the site needs: an append-only log of pours and a clock. -/
abbrev Effects : PFunctor := AppendLog Pour + Clock

/-- Read the log. -/
def readLog : FreeM Effects (List Pour) := FreeM.lift (P := Effects) (.inl .read)

/-- Answer each question from the log. A glass is recorded with the clock's time, and the
answer is the new total only if the log accepted the glass. -/
def site : Handler (FreeM Effects) Site where
  toFun
    | .total => total <$> readLog
    | .board => board <$> readLog
    | .history who => history who <$> readLog
    | .pour who => do
      let time ← FreeM.lift (P := Effects) (.inr ())
      let pour : Pour := ⟨who, time.toSecondsSinceUnixEpoch.val⟩
      match ← FreeM.lift (P := Effects) (.inl (.append pour)) with
      | .ok () => return .ok (total (← readLog))
      | .error error => return .error error

end BeerTally
