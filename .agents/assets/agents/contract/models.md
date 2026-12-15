Read when: choosing, routing, adding or naming a model, or reading what a machine can serve.

# Models and providers

Part of the Ymir contract. The prior text, including the original provider tables, is kept verbatim in
`docs/contract-history/AGENTS-2026-11-24.md`.

## Ask the machine, never a document (2026-10-24)

`bin/model/catalog.sh` is the one door to what this box can serve: `pi --list-models` behind a TOON face, across every
provider pi knows (openrouter, llama-swap, opencode-go and the fleet's llama.cpp rails, measured at 496 models over five
providers on 2026-10-24). The resolver, the spawn guard and the session digest all read that door; none keeps a second
table.

| Rule | Why |
|---|---|
| A model the catalog lists is pi's to serve | the harness follows the catalog, not a prose rule |
| opencode-go models are served through pi with that provider | they are in pi's catalog: `bin/model/catalog.sh --has opencode-go/deepseek-v4.1-flash` |
| A model the catalog does not list is a refusal | never a guess, never a silent fallback |

The audit and its evidence are in the home: `hodd/docs/audits/2026-10-24-the-model-knowledge-audited.md`.

## Online first (the model law, 2026-12-10)

The Allfather's word: *"the heart dont have gpu. and use local models only if everything else are off"*.

| Rule | What it means |
|---|---|
| Online lanes first, for every figure and every rank | a local model is not chosen to save money or by preference |
| A local rail only when every online provider is down | a measured outage; each fallback is logged |
| The heart needs no GPU | its agent work runs online |

Local rails keep their own jobs: embeddings, the meeting ear, small scoring models, and the fallback. No door enforces
or logs the fallback yet; the agent that falls back says so.

## Claude tiers: Sonnet by default

The operator's word (2026-12-14): use Sonnet and Haiku more across the fleet; running everything on Opus burns tokens.

| Tier | Work |
|---|---|
| Haiku | wakes, drains, canary rounds, pushes, pull requests, merges, receipts, status reads, simple notes |
| Sonnet | builders, research, plans, ordinary reviews, an arm holder's daily work. The default everywhere |
| Opus | a T2 review, a security or gate change, a hard debugging round, the primary on demand |

A figure's row in `config/agents.yaml` (or a machine overlay) names the tier. A Claude worker with no row takes it
from `--effort`: `high`, `xhigh` or `max` is Opus, anything else Sonnet. Haiku is named with `--model`. Each seat also
sets the harness's own default (Claude Code `model`, pi `defaultModel`), and a session goes up to Opus for one hard
turn with `/model`, then back. A standing word that names a model for a job (a reviewer, say) holds until the
operator changes it: raise it as a decision.

## One harness: pi

Pi runs **both roads**, local and online: `config/agents.yaml` in the home sets `harness.local: pi` and
`harness.online: pi`. A figure's own row may name another with `harness:`; nothing else chooses OpenCode.

## Which machine serves what

No document says which machine or port carries a model. The fleet registry is derived from each machine's capability
record: `bin/fleet/machine-record.sh show` reads the records, `bin/fleet/registry-check.sh derive` writes them into the
registry. A model lane, Apodex included, is on whichever machine's rail lists it, which need not be this one.

## What still holds from the provider era

- Ymir decouples agent logic from model providers. The counsellor (the primary) is a private agent, not routed through
  any provider. Other agents route reasoning through OpenAI-compatible endpoints, chosen with `OPENAI_BASE_URL` and
  `OPENAI_MODEL`; `opencode.json` configures the providers a dispatch may pick from.
- **One local model at a time per router.** A machine cannot serve two large GGUF models at once; swap by re-pointing
  the llama router, or by raising one seat and lowering the other. A rail on this machine answers at
  `http://127.0.0.1:8080/v1`; ask it what it serves.
- **LM Studio is retired** (*"no lm studio we not using that"*). The old table named it on `:1234`; nothing serves
  there. The model bridge no longer falls back to it: it reads its key through the vault and otherwise serves the local
  rail (plan 275 item 22).
- **Apodex** (`apodex-1.0-mini`, weights `apodex/Apodex-1.0-mini` on Hugging Face) is **Apache 2.0**, and its
  AgentHarness (`ApodexAI/AgentHarness`) is Apache 2.0 with one MIT component; Ymir is Apache 2.0, so there is no licence
  conflict. Validate it with `bin/model/apodex-smoke-test.sh` before routing research through it. Its Q4_K_M weights are
  about 21.7 GB, so it and a coding model cannot both sit resident.

## CHANGE LOG

- **2026-11-25** — written when the contract was split by topic (plan 369 item 7); its text is folded from the
  sections of the prior `AGENTS.md`, kept verbatim in `docs/contract-history/AGENTS-2026-11-24.md`.
- **2026-12-10** — an Eindri (errand registry-and-law-true), for the helm. Added *Online first* (the Allfather's word,
  plan 310 §9), *One harness: pi* and *Which machine serves what*. Was: "The default local coding model on the rail is
  `qwen3.6-35b-a3b`" and "Local models run in **pi**; hosted models run in **opencode**". Why: both were stale against
  the measured fleet and `config/agents.yaml`. Prior text: `docs/contract-history/AGENTS-2026-12-10.md`.
- **2026-12-14** — an Eindri (errand model-tier-audit). Added *Claude tiers: Sonnet by default*. Why: a 7-day audit
  found most Claude usage on Opus. Source: the operator's word of 2026-12-14, in the errand brief.
