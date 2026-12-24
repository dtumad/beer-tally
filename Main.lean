module

public import BeerTally.Web
import Examples.IO.Storage
import PolyFun.PFunctor.Handler.Sum

/-!
# The beer tally executable

`beer-tally serve DIR [PORT]` serves the site from the data directory `DIR`, which holds
`users.csv` and the log `pours.jsonl`. `beer-tally invite DIR NAME [URL]` registers a friend
and prints their sign-in link.
-/

open PFunctor Examples.IO BeerTally System

/-- Read the registered friends. A missing file means that nobody is registered. -/
def loadUsers (path : FilePath) : IO (List User) := do
  unless ← path.pathExists do return []
  IO.ofExcept ((parseUsers (← IO.FS.readFile path)).mapError fun error ↦ s!"{path}: {error}")

/-- Serve the site on the loopback address. The users file is read at each request, so an
invitation takes effect without a restart. -/
def serve (dir : FilePath) (port : UInt16) : IO UInt32 := do
  IO.FS.createDirAll dir
  Storage.withLock (dir / "lock") do
    let log ← AppendLog.openFile (ε := Pour) (dir / "pours.jsonl")
    let site : Handler IO Site := (log + clockIOHandler).comp site
    IO.println s!"beer-tally: serving {dir} on http://127.0.0.1:{port}"
    (← IO.getStdout).flush
    Web.serve (.v4 ⟨.ofParts 127 0 0 1, port⟩)
      { toFun := fun request ↦ do site.comp (pages (← loadUsers (dir / "users.csv"))) request }
    return 0

/-- Register `name` with a fresh random token and print the sign-in link. -/
def invite (dir : FilePath) (name url : String) : IO UInt32 := do
  unless validName name do
    IO.eprintln "names use a-z, 0-9 and -"
    return 2
  if (← loadUsers (dir / "users.csv")).any (·.name == name) then
    IO.eprintln s!"{name} is already registered"
    return 1
  let token := (← IO.getRandomBytes 16).foldl (init := "") fun hex byte ↦
    (hex.push (Nat.digitChar (byte.toNat / 16))).push (Nat.digitChar (byte.toNat % 16))
  IO.FS.createDirAll dir
  IO.FS.withFile (dir / "users.csv") .append fun handle ↦ handle.putStrLn s!"{name},{token}"
  IO.println s!"{url}/login/{token}"
  return 0

/-- Run the command line. -/
public def main : List String → IO UInt32
  | ["serve", dir] => serve dir 8080
  | ["serve", dir, port] => match port.toNat? with
    | some port => serve dir port.toUInt16
    | none => do IO.eprintln "PORT is a number"; return 2
  | ["invite", dir, name] => invite dir name "http://localhost:8080"
  | ["invite", dir, name, url] => invite dir name url
  | _ => do
    IO.eprintln "usage: beer-tally serve DIR [PORT] | beer-tally invite DIR NAME [URL]"
    return 2
