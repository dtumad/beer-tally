module

public import BeerTally.Site
public import Examples.IO.Web
public import Std.Time

/-!
# The pages of the beer tally

`BeerTally.pages` answers each HTTP request with a program over `BeerTally.Site` that returns
the reply. Signing in is a personal link: `/login/<token>` stores the token in a cookie, and
every other page needs that cookie. The registered friends come from a file of `name,token`
lines.
-/

@[expose] public section

namespace BeerTally

open PFunctor Examples.IO

/-! ## Registered friends -/

/-- A registered friend. -/
structure User where
  /-- The name shown on the pages and recorded with each glass. -/
  name : String
  /-- The secret in this friend's sign-in link. -/
  token : String

/-- Names and tokens use lower-case letters, digits and `-`, so they need no escaping in a
link, a cookie or the users file. -/
def validName (name : String) : Bool :=
  !name.isEmpty && name.all fun char ↦ char.isLower || char.isDigit || char == '-'

/-- Read the users file: one `name,token` per line. Blank lines and lines that start with `#`
are skipped. -/
def parseUsers (csv : String) : Except String (List User) :=
  (csv.splitOn "\n").zipIdx.filterMapM fun (line, index) ↦
    let line := line.trimAscii.toString
    if line.isEmpty || line.startsWith "#" then pure none else
    match line.splitOn "," with
    | [name, token] =>
      if validName name && validName token then pure (some ⟨name, token⟩)
      else throw s!"line {index + 1}: names and tokens use a-z, 0-9 and -"
    | _ => throw s!"line {index + 1}: expected name,token"

/-- The friend whose token is in the request's `beer` cookie. -/
def signedIn (users : List User) (request : Web.Request) : Option User := do
  let token ← request.cookies.lookup "beer"
  users.find? (·.token == token)

/-! ## Pages -/

/-- Wrap page content in the shared layout. `content` is HTML. -/
def layout (title content : String) (status : Std.Http.Status := .ok) : Web.Reply :=
  .page (status := status) <|
    "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">" ++
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" ++
    s!"<title>{Web.escape title}</title><style>" ++
    "body{font:1.1rem system-ui,sans-serif;max-width:28rem;margin:2rem auto;padding:0 1rem;" ++
    "text-align:center}nav a{margin:0 .5rem}.total{font-size:6rem;margin:1rem 0}" ++
    "button{font-size:1.5rem;padding:1rem 2rem}table{margin:1rem auto;border-collapse:collapse}" ++
    "td{padding:.3rem 1rem;text-align:left}</style></head><body>" ++
    "<nav><a href=\"/\">Total</a><a href=\"/people\">People</a></nav>" ++
    s!"<h1>{Web.escape title}</h1>{content}</body></html>"

/-- A time in seconds since the Unix epoch, shown in UTC. -/
def showTime (seconds : Int) : String :=
  (Std.Time.DateTime.ofTimestampWithZone (.ofSecondsSinceUnixEpoch (.ofInt seconds)) .UTC).format
    "uuuu-MM-dd HH:mm 'UTC'"

/-- The home page: the total and the button that records a glass. -/
def homePage (me : User) (total : Nat) : Web.Reply :=
  layout "Glasses of beer" <|
    s!"<p class=\"total\">{total}</p><form method=\"post\" action=\"/pour\">" ++
    s!"<button>+1 for {Web.escape me.name}</button></form>"

/-- The board page: each person's count, largest first, linked to their history. -/
def boardPage (board : List (String × Nat)) : Web.Reply :=
  let rows := (board.mergeSort fun a b ↦ b.2 ≤ a.2).map fun (who, count) ↦
    s!"<tr><td><a href=\"/people/{Web.escape who}\">{Web.escape who}</a></td><td>{count}</td></tr>"
  layout "Who drank what" s!"<table>{String.join rows}</table>"

/-- A history page: the times at which one person recorded a glass, newest first. -/
def historyPage (who : String) (times : List Int) : Web.Reply :=
  let rows := times.reverse.map fun time ↦ s!"<tr><td>{showTime time}</td></tr>"
  layout s!"{who}: {times.length}" s!"<table>{String.join rows}</table>"

/-- The reply to a request with no valid sign-in. -/
def unauthorizedPage : Web.Reply :=
  layout "Not signed in" "<p>Ask the host for your personal link.</p>" .unauthorized

/-- Answer one request. A sign-in link is checked against the registered tokens. Every other
request needs the cookie of a registered friend, and a glass is recorded for that friend. -/
def page (users : List User) (request : Web.Request) : FreeM Site Web.Reply :=
  match request.method, request.path with
  | .get, ["login", token] =>
    if users.any (·.token == token) then
      pure <| .redirect "/" [("Set-Cookie",
        s!"beer={token}; Path=/; Max-Age=31536000; HttpOnly; Secure; SameSite=Lax")]
    else pure unauthorizedPage
  | method, path =>
    match signedIn users request with
    | none => pure unauthorizedPage
    | some me =>
      match method, path with
      | .get, [] => homePage me <$> FreeM.lift (P := Site) .total
      | .post, ["pour"] => do
        match ← FreeM.lift (P := Site) (.pour me.name) with
        | .ok _ => return .redirect "/"
        | .error error =>
          return layout "Not recorded" s!"<p>{Web.escape error}</p>" .serviceUnavailable
      | .get, ["people"] => boardPage <$> FreeM.lift (P := Site) .board
      | .get, ["people", who] => historyPage who <$> FreeM.lift (P := Site) (.history who)
      | _, _ => pure (layout "Not found" "" .notFound)

/-- The website: each request is answered by a program over the site's interface. -/
def pages (users : List User) : Handler (FreeM Site) Web where
  toFun := page users

end BeerTally
