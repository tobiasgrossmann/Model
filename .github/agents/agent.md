# AGENTS.md

Instructions for coding agents working on the fitness-coach training-data generator.

## Goal
`node generate.mjs` (no options) writes `out/train.jsonl` and `out/val.jsonl` (`{"messages":[...]}` rows in the app's runtime format) in de, fr and it. Docs: `docs/generator.md`.

## Layout
- `generate.mjs` entry point; `src/pipeline.mjs` runs `src/sources/*` -> `src/clean.mjs` -> `src/split.mjs`.
- `specs/generator.json` all counts, seeds, limits; `specs/*.json`, `specs/templates/` content and rules; `prompts/*.md` teacher prompts.
- `src/app_format.mjs` + `specs/app.json` mirror the app (`App/FitCoachApp`); `src/rag.mjs` mirrors `RAGService.swift`.
- Tests: `node --test tests/*.test.mjs`. The teacher server is not needed: tests use `tests/helpers/stub_llm.mjs`.

## Rules
1. Prompts live in `prompts/`, texts and rules in `specs/`; numbers and limits in `specs/generator.json`. No prompt text in `.mjs` files.
2. Code decides, the LLM writes: tool calls, tool results, personas, ids, randomness and arithmetic come from code.
3. Never repair a text: a LLM text that fails a check is discarded and regenerated.
4. Keep it simple: no options, no state files, no resume. Every source exports `generate({config, rag, llm})`.
5. When a prompt or spec changes, extend the stub in `tests/helpers/stub_llm.mjs` if it depends on the prompt wording.
6. When the app's tool protocol, system prompts or RAG change, update `specs/app.json` / `specs/rag.json` and run `node tests/tool_eval/check_instructions_match.mjs` and `tests/rag.test.mjs`.
