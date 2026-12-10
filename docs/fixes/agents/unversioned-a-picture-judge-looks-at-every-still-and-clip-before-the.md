## agents · unversioned · 2026-12-10 — a picture judge looks at every still and clip before the operator, and Bragi gains the video craft

### Why
A measured audit of the video work found that the operator was the quality check: of 46 recorded faults in one test render, 30 were visible in a single still or clip. No figure's craft was to look. The new figure `picture-judge` judges each still and clip against its shot row (who, how many, what moves, what stays still) and writes one verdict per shot with its fault class. Its Norse name is proposed (Fjölsviðr, the watchman who questions every arrival at the gate) and not sealed. Bragi's card gains the video craft, loads the studio's `AGENTS.md`, prompt guide and the `utgard` door, never uploads video, and no longer says `utgard_network: none` while naming a web engine.

### Proof, on the 30 recorded picture faults
One blind run of an online vision model (Opus) on a seat that holds the media. It was given the card, the series law, each shot row as written before any fault was found, the reference pictures, the stills and six frames of each clip. It was not given the fault list. A fault counts as caught only when the verdict names it.

| Set | Caught | Missed |
|---|---|---|
| Still faults, judged on the still alone | 18 of 22 | rubbish lettering, a doubled book, three arms, a giant sunk in the ground |
| Still faults, after also judging the clips for the lettering and the book (both exist only in the clips) | 20 of 22 | three arms; the sunken giant (the shot row itself asked for it) |
| Clip faults | 6 of 8 | a blurred clip; black bars (not visible in the sampled frames) |
| **All** | **26 of 30** (24 of 30 on the first pass) | |

**It rejects too much.** Of 12 verdicts on shots with no recorded fault, 11 were `re-roll`, among them the clip the operator had named as the best in the render. Some of those reasons are real faults nobody had recorded; others are small departures from the shot row. Of all 57 first-pass verdicts only one was `keep`. So the judge finds faults, but its `keep`/`re-roll` line cannot yet gate a render by itself. The next change to the card is to separate faults a viewer would notice from small departures from the row, and to prove it again.

The sharpness and border faults belong to the mechanical clip checks, which did not run in this proof.

### Files
- `.agents/agents/picture-judge.md`
- `.agents/agents/bragi-marketer.md`
- `.agents/config/agents.yaml.example`
- `.agents/roles.yaml`
- `.agents/README.md`
- the harness links for `picture-judge` in `.claude`, `.codex`, `.cursor`, `.opencode` and `.pi`, and the missing links for two earlier figures (`andhrimnir-tokens`, `snotra-ear`)
