// Generates the fine-tuning data: out/train.jsonl and out/val.jsonl (rows of {"messages": [...]}).
// Usage: node generate.mjs     (no options; everything is configured in specs/generator.json)
// The teacher LLM is a llama.cpp server; LLAMA_URL overrides specs/generator.json -> llm.default_url.

import { runPipeline } from "./src/pipeline.mjs";

await runPipeline();
