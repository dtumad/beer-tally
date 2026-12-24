# beer-tally

A small website where a group of friends count glasses of beer together. Each registered friend
can add a glass to the shared total, see how many glasses each person has added, and see when
each person added theirs.

The site is written in Lean 4 on [PolyFun](https://github.com/Verified-zkEVM/PolyFun). It is
about 370 lines of Lean, and a few facts about it are proved.

## How it is built

The site is three polynomial interfaces and two programs between them:

```
browser ─HTTP─▶ Web ──pages──▶ Site ──site──▶ AppendLog Pour + Clock
```

| Interface | A request is | Defined in |
|---|---|---|
| `Web` | an HTTP request, answered by a reply | PolyFun, `Examples/IO/Web.lean` |
| `Site` | a question about the tally, or one more glass | [`BeerTally/Site.lean`](BeerTally/Site.lean) |
| `AppendLog Pour` | append a glass to the log, or read the log | PolyFun, `Examples/IO/AppendLog.lean` |
| `Clock` | the current time | PolyFun, `Examples/IO/Clock.lean` |

`pages` ([`BeerTally/Web.lean`](BeerTally/Web.lean)) answers each HTTP request with a program
over `Site`. `site` answers each `Site` request with a program over the log and the clock. The
log of glasses is the only state, and every page is a function of it.

The server composes these with a handler that appends to a file and reads the system clock:

```lean
let site : Handler IO Site := (log + clockIOHandler).comp site
Web.serve address (site.comp (pages users))
```

The tests compose the same `pages` and `site` with a log and a clock held in memory, and call
the result as a function from requests to replies, with no socket
([`BeerTallyTest.lean`](BeerTallyTest.lean)).

## What is proved

[`BeerTally/Spec.lean`](BeerTally/Spec.lean) proves:

- `total_eq_sum_board`: the total is the sum of the counts on the people page.
- `total_append`, `count_append`: a new glass raises the total by one, and raises the count of
  the person who poured it by one and no other count.
- `count_eq_length_history`: a person's count is the number of entries on their history page.
- `site_total_run`, `site_board_run`, `site_history_run`: a question is answered from the log
  alone and changes nothing. Two runs with the same log therefore show the same pages, which
  covers a restart.
- `entries_of_pour_ok`, `entries_of_pour_error`: a glass is acknowledged only if the log gained
  exactly that glass, and a glass that is not acknowledged leaves the log unchanged.

The last two groups are about `site` run against the log held in memory. These things are
checked by tests or at run time, and are not proved:

- The file format. Before the server writes a line, it checks that the line decodes to an
  entry with the same line. On start it refuses a log with a line that does not decode.
- A failed write, for example on a full disk. The page says that the glass was not recorded,
  and the server cuts the log file back to its last whole line.
- Durability. Each line is flushed, which does not survive every loss of power.
- The HTTP server (Lean's `Std.Http`), sign-in, and the HTML of the pages.

## Run it

You need [elan](https://github.com/leanprover/elan). The first command downloads the compiled
Mathlib, which would otherwise be built from source.

```sh
lake exe cache get
lake build                      # builds the site and runs the in-memory session test
lake exe beer-tally invite data alice http://localhost:8080
lake exe beer-tally serve data 8080
```

`invite` registers a friend: it adds a `name,token` line to `data/users.csv` and prints that
friend's personal link. Opening the link stores the token in a cookie, and every other page
needs that cookie. Names use `a-z`, `0-9` and `-`. To remove a friend, delete their line. The
server reads `users.csv` at each request, so neither change needs a restart.

The data directory holds:

| File | Contents |
|---|---|
| `users.csv` | The registered friends, one `name,token` per line ([example](users.example.csv)) |
| `pours.jsonl` | The log, one glass per line, for example `{"time":1798072000,"who":"alice"}` |
| `lock` | Held by the running server, so that only one server writes the log |

The cookie is marked `Secure`, so a browser does not send it over plain HTTP to another
machine. Chrome and Firefox do send it to `localhost`.

## Deploy it

The server listens on `127.0.0.1` and speaks HTTP without TLS, so it needs a proxy in front of
it that terminates TLS. [`deploy/`](deploy/) has a Caddy configuration and a systemd unit as
starting points. They have not been tried on a server.

The executable is one file, `.lake/build/bin/beer-tally`. It is about 140 MB, because it links
the Mathlib modules that PolyFun imports, and it needs only glibc on the server.

## Limits

- Glasses can be added and not removed. To correct a mistake, stop the server and delete the
  line from `pours.jsonl`.
- Times are shown in UTC.
- A personal link is a password. Anyone who has the link can add glasses as that friend.
- Tokens are compared with ordinary string equality, which is not constant-time.

## What VCVio could add

The friends trust the host and see each other's counts, so the site has no cryptographic claim
to prove and does not depend on [VCVio](https://github.com/Verified-zkEVM/VCVio). Two changes
would need it: sign-in tokens computed as a MAC of the name, with an unforgeability statement,
and a tally that hides each person's count from the host.

## The PolyFun dependency

`lakefile.toml` pins a commit of [PolyFun #778](https://github.com/Verified-zkEVM/PolyFun/pull/778),
which adds `Examples/IO/{Clock,AppendLog,Web}.lean`. After it merges, pin a commit of PolyFun's
main branch and run `lake update PolyFun`.
