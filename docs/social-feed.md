# Hephaestus social-feed implementation

## Current client behavior

- Compact-width windows use bottom navigation (Discover, Create, Library, Profile); regular-width windows use a sidebar. Discover is the first tab: the feed that used to be Home. The full-screen swipe feed that had the name before is gone.
- For You, Following, and Friends call distinct backend feed scopes. Friends means mutual follows.
- Every card in Discover, and every comic's page, offers the creator's profile, follow, Play, like, comments, save, share, remix, report, block, and Not interested (`HomePostCard`). The top of Discover has search (titles, creators and topics), the activity inbox, and a menu with the creator directory and feed preferences.
- New games can be published with a caption and topics from the creation completion screen. Publishing is the creator's choice and puts the game, and its comic, in Discover right away. Only words that match the backend's short safety list wait for a person first (generator `docs/MODERATION.md`).
- Discover shows one game a row, on iPad in one centered column: who made it, its comic cover, then the actions. A cover opens the game's comic: its panels, why its creator made it, Play, then the same actions. The backend lays the comic out (generator `docs/COMIC.md`). Yellow captions are the creator's own words, lilac ones were written by the generator, and VoiceOver says which.
- A cover plays its comic while it is on screen: the cover, each panel with its words, the creator's reason, and round again (`ComicReel`). Panels that can't load are left out, and none are fetched in Low Data Mode. Covers stand still under Reduce Motion, with animated images turned off in Accessibility, behind an open page or sheet, and at the largest text sizes, where the words wouldn't fit.
- A creator's own pictures and story are shown only in a comic they turn on when posting, or later from My Projects or their own comic's menu. They pick, reword and order the panels and see a preview first. A new version shows at once, unless its words match the safety list or an operator took the game's comic down before. Without one, the comic is made of what the game already shows.
- Feed impressions and play starts are submitted as lightweight social events. Completion/replay/share events can be added where the player lifecycle can report them accurately.
- Creator profiles show public posts and real relationship counts returned by the backend. The UI does not fabricate engagement metrics or avatars.
- The native player remains the immersive destination for a game.

## Backend endpoints used

- `GET /v1/feed?scope=for_you|following|friends`
- `GET /v1/users/me/saved`
- `GET /v1/users/{id}`, `POST|DELETE /v1/users/{id}/follow`
- `POST /v1/games/{id}/publish`
- `GET /v1/games/{id}/comic/draft`, `PUT|DELETE /v1/games/{id}/comic`
- `POST|DELETE /v1/games/{id}/reactions`
- `GET|POST /v1/games/{id}/comments`
- `POST|DELETE /v1/games/{id}/save`
- `POST /v1/games/{id}/report`, `POST|DELETE /v1/users/{id}/block`
- `POST /v1/games/{id}/feedback`, `POST /v1/telemetry/social-event`

## Explicit limitations

- Authentication is still the development `X-User-ID` identity and is not trusted authentication.
- Follow relationships remain process-local by deliberate deferral. Social interactions use a lightweight server-side JSON snapshot when configured by the backend; this is not a substitute for a database or multi-instance shared storage.
- Taking a game or comic down is an operator action on the generator's `/review` page, guarded by `DQ_MODERATION_TOKEN`. The word list is the only automated content check; pictures are not scanned.
- For You uses a simple explainable freshness/engagement baseline, not machine-learned personalization. Recommendation quality should be evaluated against actual usage before adding complexity.
- Media delivery remains the existing backend package/asset endpoints. CDN/object storage should be adopted only when package size, bandwidth, and latency measurements justify it.
