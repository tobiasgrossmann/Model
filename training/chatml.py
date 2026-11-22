"""ChatML rendering for Qwen3 that is byte-identical to the app prompt.

The app (LocalGGUFModelEngine.qwen3Prompt) renders:
  * system / user turns as plain ChatML
  * tool results as a user turn wrapped in <tool_response> (Qwen convention)
  * every assistant turn with an empty think block in front (thinking off) and a generation
    prompt that ends with that block, so the model continues right after it.
Keep both implementations in sync.
"""

EMPTY_THINK = "<think>\n\n</think>\n\n"


def render_chatml(messages: list[dict]) -> str:
    out = []
    for m in messages:
        role, content = m["role"], m["content"]
        if role == "tool":
            out.append(f"<|im_start|>user\n<tool_response>\n{content}\n</tool_response><|im_end|>\n")
        elif role == "assistant":
            out.append(f"<|im_start|>assistant\n{EMPTY_THINK}{content}<|im_end|>\n")
        else:
            out.append(f"<|im_start|>{role}\n{content}<|im_end|>\n")
    return "".join(out)
