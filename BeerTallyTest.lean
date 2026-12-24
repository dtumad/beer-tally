module

public import BeerTally.Spec
public import BeerTally.Web
meta import BeerTally.Spec
meta import BeerTally.Web

/-!
# A scripted session against the site in memory

The pages, the site and the in-memory effects are composed exactly as the server composes them
with the file and the system clock. The session signs in, records glasses for two friends, reads
every page, and then makes the log refuse a glass.
-/

public section

namespace BeerTallyTest

open PFunctor Examples.IO BeerTally

/-- Two registered friends. -/
def users : List User := [⟨"alice", "a1"⟩, ⟨"bob", "b2"⟩]

/-- Answer one request with the whole site in memory. -/
def ask (request : Web.Request) : StateM (LogMemory Pour × Std.Time.Timestamp) Web.Reply :=
  (memory.comp site).comp (pages users) request

/-- A request from the holder of `token`. -/
def request (method : Std.Http.Method) (path : List String) (token : String := "") :
    Web.Request :=
  { method, path, cookies := if token.isEmpty then [] else [("beer", token)] }

/-- Whether `text` contains `part`. -/
def has (text part : String) : Bool := (text.splitOn part).length > 1

/-- Run the session and check each reply. -/
def checks : IO Unit := do
  let check (name : String) (ok : Bool) : IO Unit :=
    unless ok do throw (IO.userError s!"failed: {name}")
  let start : LogMemory Pour × Std.Time.Timestamp := ({}, .ofSecondsSinceUnixEpoch (.ofInt 60))
  let (replies, state) := Id.run <| StateT.run (s := start) <| List.mapM ask [
    request .get [],
    request .get ["login", "nope"],
    request .get ["login", "a1"],
    request .post ["pour"] "a1",
    request .post ["pour"] "b2",
    request .post ["pour"] "a1",
    request .get [] "b2",
    request .get ["people"] "a1",
    request .get ["people", "alice"] "b2",
    request .get ["nowhere"] "a1"]
  match replies with
  | [anonymous, badLogin, login, pour, _, _, home, board, history, missing] =>
    check "a request without a cookie is refused" (anonymous.status == .unauthorized)
    check "an unknown token does not sign in" (badLogin.status == .unauthorized)
    check "a sign-in link sets the cookie" <| login.status == .seeOther &&
      login.headers.any fun (name, value) ↦ name == "Set-Cookie" && has value "beer=a1;"
    check "recording a glass redirects home" (pour.status == .seeOther)
    check "the home page shows the total" (has home.body ">3<")
    check "the board counts each person" <|
      has board.body "alice</a></td><td>2<" && has board.body "bob</a></td><td>1<"
    check "a history page lists each glass" <|
      has history.body "alice: 2" && has history.body "1970-01-01 00:01 UTC"
    check "an unknown page is not found" (missing.status == .notFound)
  | _ => throw (IO.userError "the session did not answer every request")
  check "the log holds the three glasses in order" <|
    state.1.entries.map (·.who) == ["alice", "bob", "alice"]
  let (refused, after) := Id.run <| (ask (request .post ["pour"] "b2")).run
    ({ state.1 with refusing := true }, state.2)
  check "a refused glass is reported" (refused.status == .serviceUnavailable)
  check "a refused glass is not recorded" (after.1.entries == state.1.entries)
  check "the users file is read" <| match parseUsers "# friends\nalice,a1\n\nbob,b2\n" with
    | .ok parsed => parsed.map (·.name) == ["alice", "bob"]
    | .error _ => false
  check "a pour survives its line format" <|
    (AppendLog.decodeLine (AppendLog.encodeLine (⟨"alice", 60⟩ : Pour))).toOption ==
      some (⟨"alice", 60⟩ : Pour)
  IO.println "beer tally: ok"

/-- info: beer tally: ok -/
#guard_msgs in
#eval checks

end BeerTallyTest
