# FitCoach training data generator

Generates de/fr/it fine-tuning data for the on-device FitCoach model (guardrail conversations, RAG-grounded answers, tool calls) and the iOS app that runs it.

Generator documentation (German): [docs/generator.md](docs/generator.md).

## Quick start
```bash
node generate.mjs
```
No options. The command writes **`out/train.jsonl`** and **`out/val.jsonl`**: one `{"messages":[...]}` per line in the exact format the app uses at runtime (app system prompts, ```` ```tool ```` blocks, RAG snippets). `training/train.py` reads these files (copy them to `training/` or adjust `training/training-config.yaml`).

Everything is configured in [specs/generator.json](specs/generator.json) (languages, rows per source, seeds, cleaning limits, split, output). The teacher model is a llama.cpp server; `LLAMA_URL` overrides `llm.default_url`. Run the tests with `node --test tests/*.test.mjs`.

### What gets generated
| Source | Written by | Content |
|---|---|---|
| `tool_templates` | code | tool calls from templates (health data, plan saving, retry variants) |
| `data_gaps` | code | unavailable or partial health data, safety limits after tool data, cross-language prompts |
| `guardrails` | teacher LLM | safety conversations G1-G17 (`specs/guardrails.json`) |
| `rag_answers` | teacher LLM | answers grounded in `rag/*.md` with `[file.md]` citations |
| `llm_tools` | teacher LLM | plan requests with save calls, health questions, save requests without a plan |

Tool calls, tool results and personas always come from code; the teacher only writes user messages, coach answers and plan texts. Texts that fail the checks are discarded and regenerated, never repaired. Afterwards the rows are cleaned (structure, language, BMI, duplicates, leaks of the evaluation prompts) and split by conversation. See [docs/generator.md](docs/generator.md).

### Fine-tuning notes (Unsloth)
Use the Qwen chat template and `train_on_responses_only` (`instruction_part="<|im_start|>user\n"`, `response_part="<|im_start|>assistant\n"`).

### Tool-call format
The app offers three tools: `get_user_health_data`, `save_food_plan`, `save_training_plan`. The model answers with exactly one fenced block:

````
```tool
{"tool":"save_training_plan","arguments":{"plan":{"days":[{"day":"Monday","title":"...","duration_minutes":30,"frequency":"...","training":"...","focus":"...","notes":"..."}]}}}
```
````

- `get_user_health_data` takes no arguments; the app answers with a `tool` message containing the health metrics.
- Save tools may only be called when the plan was already shown in the chat; otherwise the model must ask first.
- The tool-instruction block lives in `App/FitCoachApp/Services/GGUFToolProtocol.swift` and is mirrored in `src/app_format.mjs` (`node tests/tool_eval/check_instructions_match.mjs` verifies both are identical).
- Each training row's target is the last assistant message; compute the loss only on it.

### Tool-call eval
Fixed eval set (`tests/tool_eval/cases.json`, 39 cases in de/fr/it) run on-device via the Swift harness:
```bash
HARNESS_EVAL=tests/tool_eval/cases.json HARNESS_EVAL_OUT=out/eval_results.json tests/swift/LlamaEngineHarness/run.sh
```
Baseline of the untrained model: 32/39 (fails: vague plan requests trigger the health tool; "save my plan" without a plan hallucinates a save call).

## iOS app (HEICO Fitness AI)

The `App/` folder contains an iPhone SwiftUI app that runs the coach on-device.
It uses the same RAG documents (`rag/`) as the generator.

- **On-device GGUF inference** via llama.cpp (`LocalGGUFModelEngine`) — primary engine.
- **Localized coach prompts** (DE/FR/IT) loaded by `CoachPromptProvider`.
- **RAG** with token-overlap scoring + chunking (mirrored by `src/rag.mjs`).
- **Engine fallback chain**: on-device GGUF → OpenAI-compatible endpoint → rule-based fallback.

See [`App/README.md`](App/README.md) for Xcode setup, llama.cpp build steps, and model placement.