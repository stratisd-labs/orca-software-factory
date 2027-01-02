# Models

Which model each bot runs, and why.

| Bot | Model | Model ID | Why |
| --- | --- | --- | --- |
| Planner | Opus 5.6 | `claude-opus-5-6` | Few tokens, high leverage. A wrong spec wastes every run after it. |
| Designer | Opus 5.6 | `claude-opus-5-6` | A design is upstream of the whole build: a wrong screen is rebuilt by the Coder and re-reviewed. It writes no production code, so few tokens. |
| Coder | Sonnet 5.6 | `claude-sonnet-5-6` | Spends most of the tokens, on work a spec has already narrowed down. |
| Reviewer | Opus 5.6 | `claude-opus-5-6` | Must be at least as strong as the Coder, or it can't catch what the Coder missed. |
| Architect | Opus 5.6 | `claude-opus-5-6` | Few tokens, and a wrong architecture choice is expensive to undo. |

On macOS, `install.sh` sets each existing bot's model from `model_id` in `bots/<bot>/bot.yaml`. On Windows, run `orca bot set --bot <name> --model <model id>` with the same ids.

**Data retention.** Opus 5.6 requires that Anthropic keeps your data for 30 days. An organisation on zero data retention can't use it: keep the Planner, Designer, Reviewer and Architect on Opus 5.5 (`claude-opus-5-5`) and set that id in `bots/<bot>/bot.yaml` or by hand with `orca bot set`. The Reviewer must still be at least as strong as the Coder.

## The principle

Spend the strong model where a mistake is expensive and the token count is low: deciding what to build (Planner), deciding how it looks (Designer), deciding whether it's right (Reviewer) and advising on how it should be built (Architect). Spend the faster model where the volume is: writing the code to a spec that already says what done looks like.

A Reviewer on a different model from the Coder is also a more independent check. The same model tends to miss the same things it got wrong.

## When to change a model

**Coder to Opus 5.6, for one task.** When it fails review twice on something genuinely hard (a tricky concurrency bug, a subtle data migration), not when the spec was unclear. An unclear spec needs a better spec, not a stronger coder. Switch back afterwards.

**Reviewer.** Never below the Coder's model. If you ever move the Coder to Opus 5.6 for good, the Reviewer stays on Opus 5.6 too.

**Designer.** Keep it on Opus 5.6. Its output is cheap to produce and expensive to get wrong, and you approve every design in the room before the Coder starts.

**Architect.** Keep it on Opus 5.6. It is asked rarely, and its advice is upstream of the spec.

**Planner.** Keep it on the strongest model you use day to day. Grilling quality decides everything downstream.

## Models not used here

**Haiku 5.5.** Too light for any of these five roles. A good fit for a later, narrow bot: triaging incoming issues, watching CI, summarising a room.

**Fable 5.2.** Not needed for day-to-day work. Worth it for a one-off architecture session that you run yourself; the Architect bot stays on Opus.

## Measuring

The Coder's `Timing:` comment on each spec issue shows how long every step took. Before changing a model for speed, check that the model is actually the slow part: worktree setup and waiting on you often cost more than generation.
