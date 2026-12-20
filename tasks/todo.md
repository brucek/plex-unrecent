# plex-unrecent delivery plan

- [x] Inspect the requested behavior and establish safety constraints.
- [x] Build read-only candidate discovery and deterministic fuzzy selection.
- [x] Build interactive queue handling and validated selected-ID expansion.
- [x] Build the stop/backup/transaction/restart lifecycle with recovery traps.
- [x] Add documentation, license, and offline tests.
- [x] Run syntax, lint (if available), and offline tests; review the diff.
- [x] Commit the verified implementation.

## Verification plan

- Unit-style Bash tests for normalization, fuzzy ranking, duplicate queue handling,
  selected series hierarchy expansion, and backup pruning.
- `bash -n plex-unrecent` and `shellcheck plex-unrecent` when available.
- No test connects to Docker or a real Plex database.

## Review

- All title and descendant reads use the Plex SQLite executable in read-only
  mode while Plex is running; user title text is never interpolated into SQL.
- The only write uses an exact, prevalidated list of numeric metadata IDs in a
  single transaction after a backup and stop.
- The stopped-container helper uses the container image and DB owner, avoiding
  a host SQLite dependency and root-owned database side files.
- Offline checks cover normalization, fuzzy selection, duplicate prevention,
  series descendants, and timestamped backup retention.

## Unraid deployment

- [x] Confirm SSH connectivity and inspect persistent/active script copies.
- [x] Install the committed executable to persistent flash and refresh the active copy.
- [x] Verify checksums, permissions, and shell syntax on the Unraid host.

Deployment verified on the Unraid host on 2026-08-27. Both deployed copies match
SHA-256 `2512f419fff3519eb0f62b9ebe4b24af223ea392a1afb058b959f8bc67bda759`.
The previous persistent copy is retained at
`/boot/config/custom/bin/plex-unrecent.before-update-20260827-221813`.

## Live performance fix

- [x] Inspect the hung interactive matcher on the Unraid host and confirm the bottleneck.
- [x] Replace the unbounded matcher with a bounded, deterministic approach.
- [x] Test the fix offline and on the Unraid host without changing Plex data.

Confirmed the full candidate list on the Unraid host. The live `bogus` interactive
read-only path completed and cancelled normally in 4 seconds (including the
candidate query), with exit status 0.

## Plex readiness checker

- [x] Rename the command to `ready-plex` for convenient tab completion.
- [x] Add a standalone readiness checker with clear status and exit codes.
- [x] Add offline response-classification tests and usage documentation.
- [x] Test and install the checker on the Unraid host's persistent and active paths.

`ready-plex --timeout 15` completed successfully on the Unraid host against Plex's
live HTTP 200 `MediaContainer` identity response. Persistent and active copies
match SHA-256 `521f37fdd24d121b005c62a698df86c4951414d31a1ccdb0b00f4af4a13f9f71`.

## Editions, latest list, current queue (2026-12-15)

- [x] Show each movie's edition (Plex edition title, else `{edition-...}` in the path;
      file name when same-title duplicates have neither).
- [x] `list [N]` shows the latest 10 (or N) movies and can queue picks.
- [x] Rename the queue view to "Show current queue" with the `cur` command.
- [x] Offline tests for edition labels, latest ordering and queued markers.
- [x] Deploy to Monolith (persistent + active copies) and check `list` live.

Deployed 2026-12-15 from b5ec059; both copies match SHA-256
`ad2fa5e6fc5d11bd99e15914697eae4b9c0bd6a222d34dc1ad81fb735cd6d2ce`. Live read-only
run showed Apocalypse Now as {Final Cut}, {Redux}, {Theatrical} and {4K}. Previous
copy kept at `/boot/config/custom/bin/plex-unrecent.before-update-20261214-210403`.

## Partial search, list loop, broken pipes, ? help (2026-12-20)

- [x] Search finds part of a title (`water drops`), words in any order, an unfinished
      last word, and typos in a partial title. Equal matches list the newest added first.
- [x] `list` keeps asking for picks; an empty line returns to the main prompt.
- [x] `?` prints the instructions again.
- [x] No broken-pipe errors from `list` or from a search with no letters or numbers.
- [x] Offline tests, plus read-only old/new comparison on Monolith.

The pipe errors only show where SIGPIPE is ignored, so they don't appear over plain
`ssh monolith '...'`. Reproduce with `trap '' PIPE` first: the old script printed 5321
error lines for `?` and 2 for `list`; the new one prints none.

Deployed 2026-12-20 from a072c10; both copies on Monolith match SHA-256
`b7a143ced32b4b86202eed538cea288293edf746a80a31772d83c331a520ee71`. Previous copy kept at
`/boot/config/custom/bin/plex-unrecent.before-update-20261220-092758`.

Startup took about 16 seconds at this point; see the next section.

## Faster launch (2026-12-20)

- [x] Read `{edition-...}` tags inline instead of in a `$(...)` per movie (4,397 processes).
- [x] Compare old and new on the live library: all 5,321 titles identical, 16.1s to 3.4s.
- [x] Deploy to Monolith from 8f7bd5a.

Decision (Bruce): don't cache the title list. Newly added movies could be missing.
