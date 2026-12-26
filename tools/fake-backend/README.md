# Local fake backend

Runs the app and its UI tests without the live Replit deployment.

`run.sh` builds the generator server at the commit in `generator.ref`, starts it
with fresh in-memory state, and fills it with fake data from `seed.py`:

- the four shipped sample games (Bobo's Rainbow, Ribbon Mends the Sky, Penguin's
  Heartlight Rescue, Escape from the Injection), each with a poster the server
  draws at startup;
- four made-up creators (Mika Draws, Juno Plays, Otto Makes Games, Rae Pixel),
  each with display names, follows between them, and six games made from
  one-line ideas by the free heuristic generator, with posters;
- a remix of one of them, credited to the original;
- two games made from a creator's own pictures (drawn by a script, in
  `pictures/`) and posted with the comic they chose: a whole story, and one
  picture without a word;
- likes and comments on every game.

`tlsproxy` puts it on `https://localhost:8443` with a throwaway local
certificate, because the app only accepts HTTPS games, posters and player pages.
No paid model is called and nothing is sent to the live backend.

A Debug build started with the launch argument `--ui-test-create-sample-pictures`
opens Create with six pictures and a still from a video already added, for
trying games made from the creator's own content without a photo library.

## Use it

```sh
tools/fake-backend/run.sh --simulator booted
```

Then run a Debug build with the environment variable
`HEPHAESTUS_BACKEND_URL=https://localhost:8443` (Xcode: Edit Scheme > Run >
Arguments > Environment Variables). Release builds ignore it.

Add `HEPHAESTUS_FAKE_USER=fake-mika` (or another creator id from `seed.py`) to be
signed in as that made-up creator, for example to see their activity inbox. It
only works in Debug builds running against a fake backend.

UI tests pass it to the app through `XCUIApplication.hephaestus()`; set
`TEST_RUNNER_HEPHAESTUS_BACKEND_URL` for `xcodebuild test` (CI does this through
`$GITHUB_ENV`).

### Try the access code sign-in

`run.sh` also starts a second, empty server on `https://localhost:8444` with
real sessions and the made-up access code `practice-code`. Point
`HEPHAESTUS_BACKEND_URL` at it, without `HEPHAESTUS_FAKE_USER`, and sign in from
Profile. Its account is kept in the simulator's Keychain; the server forgets it
when it restarts.

Stop it with `tools/fake-backend/run.sh --stop`.

## Update the generator

Put a newer generator commit in `generator.ref`. The fake backend then serves
that commit's player runtime and API.
