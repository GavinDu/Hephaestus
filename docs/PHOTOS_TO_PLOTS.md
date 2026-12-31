# From photos to a plot

Create reads what a creator adds, cuts out every thing in it, works out how
the things belong together, and suggests plots that link them. All of it runs
on the phone, by Apple's Vision and plain rules. No language model is asked,
and none is needed: Apple's own on-device model needs an iPhone 15 Pro or
newer, and this works the same on an iPhone 12.

| Step | File | How |
| --- | --- | --- |
| What is in it | `CreateObjects.swift` | Vision's foreground masks, one for each thing. What Vision saw (a pet, somebody, something that stands out) and didn't cut out is looked at again close up. Each thing is named from its cut-out and from the photo right around it |
| A video | `CreateObjects.swift` | the sharpest frame, and an early and a late one: things that come into it later, and which way each goes once the camera's own movement is taken off (read from the largest strip with nothing in it) |
| How they belong together | `CreateLinks.swift` | geometry (holds, rides, is next to), movement (goes after), likeness (the same toy in two photos), and what likes what |
| The plot | `CreatePlots.swift` | ten shapes: somebody is lost, a chase, something to bring back, a trip, a party, a journey, a team, toys that wake up, a map, the way home. Each is scored by the links it stands on and by how much of what they added has a part in it |
| The words | `CreateDraft.swift` (`CreateGame`) | slots filled with their own cast, so a new name shows at once |

## Rules

- Every other thing in a photo is a `CreatePicture` with `isPart`, so parts,
  names, taking out and sending work as for any picture. There is room for ten;
  a photo goes before one more thing found in another.
- Nothing is cut in half: a thing found close up counts only when the close-up
  didn't cut it.
- Somebody is a person and nothing more. Whether two photos show the same person
  is never looked at. Somebody small behind the others is left alone.
- A creator's choice always wins: a part, a name, an idea, a story of their own.
- Where things were, when a photo was taken and how things look stay on the
  phone (`CreateSpot`). Sent are the cut-outs, names and parts on the page, and
  the lines of the plot, marked as suggested (`story_from`).
- Plots show only with a server that takes them (`limits.plots` in
  `GET /v1/templates`). Without it Create suggests games as before.

## Known limits

- Animals that touch (a giraffe in front of a zebra, a herd) stay one cut-out:
  Vision gives one mask for them.
- Thin things, such as a bicycle's frame, and something with too little of an
  outline are not cut out. They can still be named as part of the photo.
- When what is in a video fills the frame, the camera's movement can't be told
  from theirs, so nobody is said to chase anybody.
