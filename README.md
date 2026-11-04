# Generation Quick Doc

## Main command
```bash
node run_generation_campaign.mjs --target 2000 --count 1 --fresh
```

## Training data (one command, one output file)
```bash
node run_generation_campaign.mjs --target 2000
```
Stop it with Ctrl+C whenever you like. The file to fine-tune on is always **`out/finetune_data.jsonl`**: one `{"messages":[...]}` per line in the exact format the app uses at runtime (app system prompts, ```` ```tool ```` blocks, RAG snippets), cleaned and deduplicated.

It is rebuilt automatically after the warm-up, after every fill cycle and when you press Ctrl+C (wait a few seconds until it prints "wrote N rows"). Everything else is intermediate data in `out/work/` (generator output `generated.jsonl`, `generator_validated.jsonl`, `flagged.jsonl`, `rejects.log`, `review.jsonl`, the numbered build steps, and `report.json` with the quality metrics).

What the campaign mixes together:
- guardrail conversations from `generate.mjs` (converted to the app format),
- RAG-grounded answers citing `[file.md]` (once at the start, then 1 per language every 10 batches; `--rag-every 0` = off),
- templated tool-call scenarios (health data, save plan, save without plan, small talk), created once into `out/work/2_tool_scenarios.jsonl`,
- LLM-written tool scenarios from `scripts/generate_tool_llm.mjs` into `out/work/4_tool_llm.jsonl` (once at the start, then 1 episode per language every 5 batches; `--tool-every 0` = off): varied requests and plan content (diets, allergies, equipment, time limits), plan text and `save_*_plan` call built from the same days, health questions answered from a random `get_user_health_data` result (only real values allowed), and "save without a plan" replies.

`--fresh` clears all generated data in `out/work/` (except the document seed cache) and `out/finetune_data.jsonl`.

Fine-tuning notes (Unsloth): use the Qwen chat template and `train_on_responses_only` (`instruction_part="<|im_start|>user\n"`, `response_part="<|im_start|>assistant\n"`); split off a validation set with `dataset.train_test_split(test_size=0.05)`.

The individual steps can still be run by hand (`scripts/export_app_format.mjs`, `scripts/generate_rag_grounded.mjs`, `scripts/generate_tool_scenarios.mjs`, `scripts/clean_and_report.mjs`), but that is not necessary.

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

## What this command actually does
- Runs `generate.mjs` for each guardrail/language batch.
- Validation happens inline inside `generate.mjs` using `src/validation/index.mjs`.
- Uses `out/work/generated.jsonl` as the progress source.
- `--fresh` clears `out/work/generated.jsonl`, `out/work/generator_validated.jsonl`, `out/work/flagged.jsonl`, `out/work/rejects.log` first.
- Includes a warm-up pass over all `guardrail x language (de/fr/it)` combinations unless `--skip-warmup` is set.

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
- `generate.mjs --count` is capped at **3** examples per call (hard cap in code).
- Campaign progress increases when examples pass inline validation and are written to `generated.jsonl`.
- If many examples are flagged, campaign can run long with slow progress.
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