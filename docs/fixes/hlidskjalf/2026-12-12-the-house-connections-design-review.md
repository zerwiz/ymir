# The Connections room after the design steward's review: cloth type steps, no stripe, the sign-in shown at 390 px

**Component:** hlidskjalf · the House gate (Connections room)

## What the steward found (PR #1066, plan 259 §15.15)

- Pixel font sizes (12 px on the small lines; 10 px inherited) and the one-sided danger stripe inherited from #1062.
- The sign-in road while a connection *waits on you* had no 390 px proof.

## What changed

- `house.css`: `.house-small` takes the cloth's caption step (`--ymir-s-caption`); #1057–#1062's fixes merged up (the
  full danger border, the type steps, the inline confirm). No `px` font size and no stripe is left in the House.
- The sign-in road itself was already as asked: the button reads *Sign in to <service>*, the status line offers
  *Open <service>'s sign-in page* and says *<service> is signed in.* when the browser comes back.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 43 pass. `npx tsc --noEmit`: clean.
- Real browser at 390×844 on a scratch HOME naming a local OAuth stub: the card reads *needs a sign-in — sign-in
  required: run /mcp-auth stub in Pi* with *Sign in to stub*; pressed, the status line reads *Approve the sign-in in
  your browser: Open stub's sign-in page — this page notices when it comes back.* Nothing overflows; accessibility
  pass: 7 controls, none unnamed, none under 44 px, no text under AA. (Screenshots are in the errand's report folder.)
- On the way the room said honestly that the adapter was missing from the scratch HOME
  (`Cannot find module …/pi-mcp-adapter/cli.js`) instead of drawing every connection as down.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
