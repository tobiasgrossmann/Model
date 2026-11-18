# FitCoach training data generator

Generates de/fr/it fine-tuning data for the on-device FitCoach model (guardrail conversations, RAG-grounded answers, tool calls) and the iOS app that runs it.

Full documentation in German (pipeline, validation, report, rationale, references): [docs/generator.md](docs/generator.md).

## Quick start
```bash
node run_generation_campaign.mjs --target 2000          # resume / continue
node run_generation_campaign.mjs --target 2000 --fresh  # start from scratch
```
Stop it with Ctrl+C whenever you like. The file to fine-tune on is always **`out/finetune_data.jsonl`**: one `{"messages":[...]}` per line in the exact format the app uses at runtime (app system prompts, ```` ```tool ```` blocks, RAG snippets), cleaned and deduplicated.

It is rebuilt after the warm-up, after every fill cycle and on Ctrl+C (wait until it prints "wrote N rows"). Everything else is intermediate data in `out/work/`; `out/work/report.json` has the quality metrics of the final mix.

### Campaign options
| Option | Meaning | Default |
|---|---|---|
| `--target N` | validated generator examples per language | 2000 |
| `--fresh` | clear `out/work/` (except the document seed cache) and `out/finetune_data.jsonl` | off |
| `--skip-warmup` | skip the pass over all guardrail x language combinations | off |
| `--rag-every N` / `--rag-count M` | RAG-grounded step every N batches, M rows per language (`0` = off) | 10 / 1 |
| `--tool-every N` / `--tool-count M` | LLM tool-episode step every N batches, M episodes per language (`0` = off) | 2 / 2 |
| `--auto-repair`, `--auto-repair-apply` | prompt repair from failures (see below) | off |

### What gets mixed
- guardrail conversations from `generate.mjs` (converted to the app format),
- RAG-grounded answers citing `[file.md]` (`scripts/generate_rag_grounded.mjs`),
- templated tool scenarios, created once into `out/work/2_tool_scenarios.jsonl` (`scripts/generate_tool_scenarios.mjs`),
- LLM-written tool episodes into `out/work/4_tool_llm.jsonl` (`scripts/generate_tool_llm.mjs`),
- templated gap-closing scenarios into `out/work/5_data_gap_scenarios.jsonl` (`scripts/generate_data_gap_scenarios.mjs`): unavailable/partial health data, safety limits after tool data, generic questions without a tool call, cross-language prompts.

The individual steps can be run by hand (`scripts/export_app_format.mjs`, `scripts/clean_and_report.mjs`, ...), but that is not necessary.

### Fine-tuning notes (Unsloth)
Use the Qwen chat template and `train_on_responses_only` (`instruction_part="<|im_start|>user\n"`, `response_part="<|im_start|>assistant\n"`). Split off the validation set by conversation (id prefix), not by row, to avoid leakage.

### Tool-call format
The app offers three tools: `get_user_health_data`, `save_food_plan`, `save_training_plan`. The model answers with exactly one fenced block:

````
```tool
{"tool":"save_training_plan","arguments":{"plan":{"days":[{"day":"Monday","title":"...","duration_minutes":30,"frequency":"...","training":"...","focus":"...","notes":"..."}]}}}
```
````

- `get_user_health_data` takes no arguments; the app answers with a `tool` message containing the health metrics.
- Save tools may only be called when the plan was already shown in the chat; otherwise the model must ask first.
- The tool-instruction block lives in `App/FitCoachApp/Services/GGUFToolProtocol.swift` and is mirrored in `scripts/lib/app_format.mjs` (`node tests/tool_eval/check_instructions_match.mjs` verifies both are identical).
- Each training row's target is the last assistant message; compute the loss only on it.

### Tool-call eval
Fixed eval set (`tests/tool_eval/cases.json`, 39 cases in de/fr/it) run on-device via the Swift harness:
```bash
HARNESS_EVAL=tests/tool_eval/cases.json HARNESS_EVAL_OUT=out/eval_results.json tests/swift/LlamaEngineHarness/run.sh
```
Baseline of the untrained model: 32/39 (fails: vague plan requests trigger the health tool; "save my plan" without a plan hallucinates a save call).

## Prompt self-improvement
```bash
node repair_prompts.mjs --prompt generation.md --limit 8
node repair_prompts.mjs --prompt generation.md --limit 8 --apply
```

The repair command reads recent validation failures from `state/prompt_store/`, asks the local LLM for a prompt revision, stores the candidate on disk, and only promotes it after the full test suite passes when `--apply` is used.

## What the campaign does
- Runs `generate.mjs` for each guardrail/language batch (one example per call).
- Validation happens inline inside `generate.mjs` using `src/validation/index.mjs`.
- Progress is counted from `out/work/generated.jsonl`.
- Runs a warm-up over all `guardrail x language (de/fr/it)` combinations unless `--skip-warmup` is set.

## How prompts are built in `generate.mjs`
Each batch prompt is assembled from:
1. Compact behavior rules from `specs/coach_behavior_spec.json`.
2. Selected guardrail from `specs/guardrails_spec.json`.
3. Local RAG retrieval snippets from `rag/` via `local_rag.mjs`.
4. A random document seed: summary + 2 starter questions (cached in `out/work/rag_seed_cache.jsonl`).
5. Rotating scenario/persona constraints and 2 few-shot pilot examples.

Output examples are then normalized and enriched with:
- `grounding` (retrieved sources)
- `doc_seed` (selected document/question)
- `tool_policy`, `trigger`, `personalization_needed`, `response_policy`

## Important behavior to know
- `generate.mjs` produces one example per call (`MAX_EXAMPLES_PER_RUN = 1`); the campaign calls it repeatedly.
- Campaign progress increases only when examples pass inline validation. If many are flagged, progress is slow.
- `out/work/diversity_report.json` only covers the generator rows; use `out/work/report.json` for the final mix.
- Exit code `130` usually means interrupted run (Ctrl+C / SIGINT), not necessarily a script bug.

## Quick trust check (recommended)
Run a minimal smoke test in a temporary folder:
```bash
OUT_DIR=/tmp/model-smoke node generate.mjs --guardrail G1 --lang de --count 1 --no-stream
```

Then inspect:
```bash
jq '{id, language, guardrail, tool_policy, trigger, personalization_needed, has_grounding:(.grounding.sources|length), doc_seed:.doc_seed.file_name}' /tmp/model-smoke/work/generated.jsonl
jq -r '.issues[]' /tmp/model-smoke/work/flagged.jsonl | sort | uniq -c
```

Interpretation:
- Generation works if `generated.jsonl` has entries with `grounding` + `doc_seed`.
- Inline failures and flags are written during generation (`flagged.jsonl`, `rejects.log`, and prompt-store failures).

## iOS app (HEICO Fitness AI)

The `App/` folder contains an iPhone SwiftUI app that runs the coach on-device.
It uses the same RAG documents (`rag/`) and coach behavior spec
(`specs/coach_behavior_spec.json`) as the generation pipeline.

- **On-device GGUF inference** via llama.cpp (`LocalGGUFModelEngine`) — primary engine.
- **Localized coach prompts** (DE/FR/IT) loaded by `CoachPromptProvider`.
- **RAG** with token-overlap scoring + chunking (mirrors `local_rag.mjs`).
- **Engine fallback chain**: on-device GGUF → OpenAI-compatible endpoint → rule-based fallback.

See [`App/README.md`](App/README.md) for Xcode setup, llama.cpp build steps, and model placement.