// Minimal client for the llama.cpp server used by the generator scripts.

export const SERVER_URL = process.env.LLAMA_URL || "http://game.local:8080/v1/chat/completions";

export async function callServer(messages, { temperature, maxTokens }) {
  const res = await fetch(SERVER_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    signal: AbortSignal.timeout(180_000),
    body: JSON.stringify({
      messages,
      temperature,
      top_p: 0.95,
      max_tokens: maxTokens,
      stream: false,
      chat_template_kwargs: { enable_thinking: false },
    }),
  });
  if (!res.ok) throw new Error(`Server error ${res.status}: ${await res.text()}`);
  const data = await res.json();
  return (data?.choices?.[0]?.message?.content || "").trim();
}

export function isUnreachable(err) {
  return /fetch failed|ECONNREFUSED|ENOTFOUND/.test(String(err?.cause || err?.message));
}

// Tracks consecutive request failures so a broken server setup stops the script with a clear message.
export function createFailureGuard(limit = 6) {
  let consecutive = 0;
  return {
    ok() {
      consecutive = 0;
    },
    fail(err) {
      console.error(`\nrequest failed: ${err.message}`);
      consecutive++;
      if (isUnreachable(err)) {
        console.error(`Server not reachable at ${SERVER_URL}. Set LLAMA_URL or start the server.`);
        process.exit(1);
      }
      if (consecutive >= limit) {
        console.error(`${limit} requests in a row failed; giving up.`);
        process.exit(1);
      }
    },
  };
}
