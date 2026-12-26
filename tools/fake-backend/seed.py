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
import base64
import json
import pathlib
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

# A remix, so a post can say what it was made from and Mika's activity
# inbox has one: (remixer id, index of the original in GAMES, caption, topics).
REMIX = ("fake-rae", 0, "Same bunny, twice the speed.", ["animals", "arcade"])

# Games made from a creator's own pictures and story, posted with a comic they
# chose. The pictures are drawings made by a script for this backend. Each
# asset is (file, caption, role); a comic panel is (asset number, words, speech).
# Their topics are ones used above: more would push buttons off the topic sheet.
COMIC_GAMES = [
    {"creator": "fake-juno", "title": "Mochi the Cat", "idea": "a cat catches falling fish",
     "caption": "I drew my cat.", "topics": ["animals", "casual"], "story": [],
     "assets": [("cat.jpg", "my cat Mochi", "hero")],
     # One picture and not a word: still a comic.
     "comic": {"why": "", "panels": [(1, "", False)]}},
    {"creator": "fake-rae", "title": "Pip's Little Light", "idea": "a snail carries a light up the hill",
     "caption": "My first story game.", "topics": ["animals", "cozy"],
     "assets": [("pip-cover.jpg", "Pip the snail", "hero"), ("pip-hill.jpg", "the big hill", "place"),
                ("pip-fireflies.jpg", "fireflies", "goodie"), ("pip-shadows.jpg", "the shadows", "hazard"),
                ("pip-bedroom.jpg", "Theo's room", "place")],
     "story": ["Pip is small, and the hill is big.", "The fireflies share their light.",
               "\"Boo!\" said the shadows.", "Now Theo sleeps with a little light."],
     "comic": {"why": "My little brother Theo is scared of the dark. I wanted him to see that a small light can go a long way.",
               "panels": [(1, "", False), (2, "Pip is small, and the hill is big.", False),
                          (3, "The fireflies share their light.", False), (4, "\"Boo!\" said the shadows.", True),
                          (5, "Now Theo sleeps with a little light.", False)]}},
]
PICTURES = pathlib.Path(__file__).resolve().parent / "pictures"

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


def content_kit(game):
    """The request a creator's app sends for their own pictures and story."""
    return {"title": game["title"], "story": game["story"], "assets": [
        {"image": {"data_url": "data:image/jpeg;base64,"
                   + base64.b64encode((PICTURES / name).read_bytes()).decode()},
         "caption": caption, "role": role}
        for name, caption, role in game["assets"]]}


def make_game(client, user, idea, parent=None, content=None):
    body = {"intent": idea, "elements": [], "keywords": [], "auto_confirm": True}
    if content:
        body = {"intent": idea, "content": content, "auto_confirm": True}
    if parent:
        body = {"parent_game_id": parent, "auto_confirm": True, "recipe_changes": {"pace": "fast"}}
    created = client.call("POST", "/v1/games", user=user, body=body)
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

    def publish(gid, user, body):
        c.call("POST", f"/v1/games/{gid}/publish", user=user, body=body)
        c.call("POST", f"/v1/games/{gid}/moderation", user="fake-moderator",
               headers={"X-Moderation-Token": args.moderation_token},
               body={"status": "approved", "reason": "fake backend seed"})

    seeded = []
    remix_id = None
    comics = []
    for i, (user, idea, caption, topics) in enumerate(GAMES):
        if i == len(GAMES) - 1:
            # Just before the last game, which stays the newest post.
            remixer, original, remix_caption, remix_topics = REMIX
            parent = seeded[original]["game_id"]
            remix_id = make_game(c, remixer, None, parent=parent)
            publish(remix_id, remixer, {"caption": remix_caption, "topics": remix_topics,
                                        "remix_parent_id": parent, "allow_remixes": True})
            print(f"seeded {remix_id} by {remixer}: remix of {parent}")
            for game in COMIC_GAMES:
                gid = make_game(c, game["creator"], game["idea"], content=content_kit(game))
                publish(gid, game["creator"], {
                    "caption": game["caption"], "topics": game["topics"], "allow_remixes": True,
                    "comic": {"why": game["comic"]["why"], "panels": [
                        {"picture": f"asset_{n}", "text": text, "speech": speech}
                        for n, text, speech in game["comic"]["panels"]]}})
                comics.append(gid)
                print(f"seeded {gid} by {game['creator']}: comic of {game['title']}")
        gid = make_game(c, user, idea)
        publish(gid, user, {"caption": caption, "idea": idea, "topics": topics, "allow_remixes": True})
        seeded.append({"game_id": gid, "creator": user, "idea": idea})
        print(f"seeded {gid} by {user}: {idea}")

    all_games = [g["game_id"] for g in seeded] + INVENTORY_GAME_IDS + [remix_id] + comics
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
            json.dump({"creators": [u for u, _ in CREATORS], "games": seeded, "remix": remix_id, "comics": comics}, f, indent=2)
    print(f"fake backend seeded: {len(seeded)} new games, 1 remix, {len(comics)} comics, {len(CREATORS)} creators")


if __name__ == "__main__":
    main()
