module

public import BeerTally.Site
public import PolyFun.PFunctor.Handler.Stateful.Combinators
public import Mathlib.Algebra.BigOperators.Group.List.Lemmas

/-!
# What the beer tally guarantees

The first four theorems relate the pages: they are views of one log, so they agree. The others
run `BeerTally.site` against `BeerTally.memory`, the log held in memory with a deterministic
clock. They say that a question is answered from the log alone and changes nothing, and that a
glass is acknowledged only when the log gained exactly that glass.
-/

public section

namespace BeerTally

open PFunctor Examples.IO Std.Time

/-! ## The pages agree with each other -/

/-- The total is the sum of the counts on the board. -/
theorem total_eq_sum_board (log : List Pour) : total log = ((board log).map Prod.snd).sum := by
  simp [total, board, count, Function.comp_def, List.sum_map_count_dedup_eq_length]

/-- A new glass raises the total by one. -/
theorem total_append (log : List Pour) (pour : Pour) : total (log ++ [pour]) = total log + 1 := by
  simp [total]

/-- A new glass raises the count of the person who poured it by one, and no other count. -/
theorem count_append (who : String) (log : List Pour) (pour : Pour) :
    count who (log ++ [pour]) = count who log + if pour.who = who then 1 else 0 := by
  simp [count, List.count_singleton]

/-- A person's count is the number of entries on their history page. -/
theorem count_eq_length_history (who : String) (log : List Pour) :
    count who log = (history who log).length := by
  rw [count, history, List.length_map, List.count_eq_countP, List.countP_map,
    List.countP_eq_length_filter]
  congr 2

/-! ## The site against a log held in memory -/

/-- The effects in memory: the log is a list that can be set to refuse appends, and the clock
advances by one second at each reading. -/
@[expose]
def memory : Handler.Stateful Id (LogMemory Pour × Timestamp) Effects :=
  Handler.Stateful.sum logMemoryHandler clockMemoryHandler

variable (state : LogMemory Pour) (log : List Pour) (time : Timestamp) (who : String)

/-- The total page is `total` of the log, and asking for it changes nothing. -/
theorem site_total_run :
    memory.run (site .total) (state, time) = (total state.entries, (state, time)) := rfl

/-- The board page is `board` of the log, and asking for it changes nothing. -/
theorem site_board_run :
    memory.run (site .board) (state, time) = (board state.entries, (state, time)) := rfl

/-- A history page is `history` of the log, and asking for it changes nothing. -/
theorem site_history_run :
    memory.run (site (.history who)) (state, time) =
      (history who state.entries, (state, time)) := rfl

/-- Recording a glass reads the clock once, adds that glass at the end of the log, and answers
with the new total. -/
theorem site_pour_run :
    memory.run (site (.pour who)) (⟨log, false⟩, time) =
      (.ok (total (log ++ [⟨who, time.toSecondsSinceUnixEpoch.val⟩])),
        (⟨log ++ [⟨who, time.toSecondsSinceUnixEpoch.val⟩], false⟩,
          time + (1 : Second.Offset))) := rfl

/-- When the log refuses the glass, the answer is the refusal and the log is unchanged. -/
theorem site_pour_run_refusing :
    memory.run (site (.pour who)) (⟨log, true⟩, time) =
      (.error "the log refused the entry", (⟨log, true⟩, time + (1 : Second.Offset))) := rfl

/-- A glass is acknowledged only if the log gained exactly that glass, and the acknowledgement
carries the new total. -/
theorem entries_of_pour_ok (n : Nat)
    (h : (memory.run (site (.pour who)) (state, time)).1 = .ok n) :
    (memory.run (site (.pour who)) (state, time)).2.1.entries =
        state.entries ++ [⟨who, time.toSecondsSinceUnixEpoch.val⟩] ∧
      n = total state.entries + 1 := by
  obtain ⟨log, refusing⟩ := state
  cases refusing
  · simp only [site_pour_run] at h ⊢
    exact ⟨trivial, by rw [← Except.ok.inj h, total_append]⟩
  · simp [site_pour_run_refusing] at h

/-- A glass that is not acknowledged leaves the log unchanged. -/
theorem entries_of_pour_error (error : String)
    (h : (memory.run (site (.pour who)) (state, time)).1 = .error error) :
    (memory.run (site (.pour who)) (state, time)).2.1 = state := by
  obtain ⟨log, refusing⟩ := state
  cases refusing
  · simp [site_pour_run] at h
  · simp [site_pour_run_refusing]

end BeerTally
