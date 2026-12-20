#!/usr/bin/env python3
"""Seed the local fake backend with made-up creators, games and social activity.

Everything here is fake test data for the simulator and CI. It runs against a
local generator server started by tools/fake-backend/run.sh with the insecure
development identity header (X-User-ID) switched on. Never point it at the
live backend: it refuses any host other than localhost.

Games are made from one-line ideas by the free heuristic generator, so no
paid model is called. Each published game gets a poster from the server.
"""
import argparse
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

# Made-up creators. Ids are stable so tests can refer to them.
CREATORS = [
    ("fake-mika", "Mika Draws"),
    ("fake-juno", "Juno Plays"),
    ("fake-otto", "Otto Makes Games"),
    ("fake-rae", "Rae Pixel"),
]

# (creator id, idea, caption, topics)
GAMES = [
    ("fake-mika", "a bunny catches falling carrots and dodges rocks",
     "My first game! Catch every carrot.", ["animals", "casual"]),
    ("fake-juno", "a rocket dodges asteroids in space and collects stars",
     "How long can you last out there?", ["space", "arcade"]),
    ("fake-rae", "a cat catches falling fish and avoids rain clouds",
     "Drew this on the bus this morning.", ["animals", "cozy"]),
    ("fake-mika", "a dragon collects gems and dodges fireballs",
     "Gem hunting with my dragon.", ["fantasy", "arcade"]),
    ("fake-juno", "a penguin slides to catch snowflakes and dodges icicles",
     "Winter mood.", ["winter", "casual"]),
    # Seeded last, so it is the newest post and leads the feed. Its title
    # ("Frog's Tap Party") types cleanly in the search tests.
    ("fake-otto", "a frog taps flies over the pond",
     "Tap fast. The flies get quicker.", ["animals", "tap"]),
]

COMMENTS = [
    ("fake-juno", "This is so good, I got 14!"),
    ("fake-otto", "The art is adorable."),
    ("fake-rae", "Can I remix this one?"),
]

# The ids the shipped inventory games use on the generator server.
INVENTORY_GAME_IDS = [
    "sample-rainbow-bear", "sample-ribbon-sky",
    "penguin-heartlight-rescue", "escape-from-injection",
]


class Client:
    def __init__(self, base, moderation_token):
        parsed = urllib.parse.urlparse(base)
        if parsed.hostname not in ("localhost", "127.0.0.1"):
            sys.exit(f"seed.py only seeds a local fake backend, not {base}")
        self.base = base.rstrip("/")
        self.moderation_token = moderation_token

    def call(self, method, path, user=None, body=None, headers=None, ok=(200, 201, 202, 204)):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(self.base + path, data=data, method=method)
        req.add_header("Content-Type", "application/json")
        if user:
            req.add_header("X-User-ID", user)
        for k, v in (headers or {}).items():
            req.add_header(k, v)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as err:
            text = err.read().decode(errors="replace")
            if err.code in ok:
                return {}
            raise RuntimeError(f"{method} {path} -> {err.code}: {text[:300]}") from None


def wait_ready(client, seconds):
    deadline = time.time() + seconds
    while time.time() < deadline:
        try:
            client.call("GET", "/healthz")
            return
        except Exception:
            time.sleep(0.5)
    sys.exit("fake backend did not become healthy")


def make_game(client, user, idea):
    created = client.call("POST", "/v1/games", user=user,
                          body={"intent": idea, "elements": [], "keywords": [], "auto_confirm": True})
    game = created.get("game") or {}
    job = created.get("job") or {}
    game_id = game.get("game_id") or created.get("game_id")
    job_id = job.get("job_id") or game.get("job_id") or created.get("job_id")
    if not game_id:
        raise RuntimeError(f"create returned no game id: {created}")
    deadline = time.time() + 60
    while time.time() < deadline:
        status = client.call("GET", f"/v1/jobs/{job_id}", user=user) if job_id else {}
        game = client.call("GET", f"/v1/games/{game_id}", user=user)
        game = game.get("game") or game
        state = (game.get("status") or "").lower()
        if state == "ready":
            return game_id
        if state == "failed" or (status.get("status") or "").lower() == "failed":
            raise RuntimeError(f"generation failed for {idea!r}: {status or game}")
        time.sleep(0.4)
    raise RuntimeError(f"generation timed out for {idea!r}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", default="http://localhost:8080")
    ap.add_argument("--moderation-token", default="fake-moderator")
    ap.add_argument("--summary", help="write the seeded ids here as JSON")
    args = ap.parse_args()
    c = Client(args.base, args.moderation_token)
    wait_ready(c, 60)

    for user, name in CREATORS:
        c.call("PUT", "/v1/users/me/profile", user=user, body={"display_name": name})
    c.call("PUT", "/v1/users/me/profile", user="doodlequest", body={"display_name": "DoodleQuest"})

    seeded = []
    for user, idea, caption, topics in GAMES:
        gid = make_game(c, user, idea)
        c.call("POST", f"/v1/games/{gid}/publish", user=user,
               body={"caption": caption, "idea": idea, "topics": topics, "allow_remixes": True})
        c.call("POST", f"/v1/games/{gid}/moderation", user="fake-moderator",
               headers={"X-Moderation-Token": args.moderation_token},
               body={"status": "approved", "reason": "fake backend seed"})
        seeded.append({"game_id": gid, "creator": user, "idea": idea})
        print(f"seeded {gid} by {user}: {idea}")

    all_games = [g["game_id"] for g in seeded] + INVENTORY_GAME_IDS
    for i, gid in enumerate(all_games):
        for j, (user, _) in enumerate(CREATORS):
            if (i + j) % 2 == 0:
                c.call("POST", f"/v1/games/{gid}/reactions", user=user, body={"reaction": "like"})
        for k, (user, text) in enumerate(COMMENTS[: 1 + i % len(COMMENTS)]):
            c.call("POST", f"/v1/games/{gid}/comments", user=user, body={"body": text},
                   headers={"Idempotency-Key": f"seed-{gid}-{k}"})
    # Deterministic follows: everyone follows the next two creators.
    for i, (user, _) in enumerate(CREATORS):
        for step in (1, 2):
            other = CREATORS[(i + step) % len(CREATORS)][0]
            c.call("POST", f"/v1/users/{other}/follow", user=user)

    if args.summary:
        with open(args.summary, "w") as f:
            json.dump({"creators": [u for u, _ in CREATORS], "games": seeded}, f, indent=2)
    print(f"fake backend seeded: {len(seeded)} new games, {len(CREATORS)} creators")


if __name__ == "__main__":
    main()
