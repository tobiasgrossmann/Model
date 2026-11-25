// Client for the teacher model: a llama.cpp server with an OpenAI-compatible chat endpoint.

// settings: the "llm" block of specs/generator.json. Tests pass a stub with the same shape:
//   { concurrency, complete(messages, {temperature, maxTokens}) -> Promise<string> }
export function createLlm(settings) {
  const url = process.env.LLAMA_URL || settings.default_url;

  async function request(messages, { temperature, maxTokens }) {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      signal: AbortSignal.timeout(settings.timeout_ms),
      body: JSON.stringify({
        messages,
        temperature,
        top_p: settings.top_p,
        max_tokens: maxTokens,
        stream: false,
        chat_template_kwargs: { enable_thinking: false },
      }),
    });
    if (!response.ok) throw new Error(`LLM server answered ${response.status}: ${await response.text()}`);
    const data = await response.json();
    return String(data?.choices?.[0]?.message?.content ?? "").trim();
  }

  async function complete(messages, options) {
    let lastError;
    for (let attempt = 0; attempt <= settings.request_retries; attempt++) {
      try {
        return await request(messages, options);
      } catch (error) {
        lastError = error;
        if (attempt < settings.request_retries) await new Promise((resolve) => setTimeout(resolve, settings.retry_delay_ms * (attempt + 1)));
      }
    }
    throw new Error(`LLM request failed (${url}): ${lastError.cause?.code || lastError.message}. Set LLAMA_URL or start the server.`);
  }

  return { concurrency: settings.concurrency, complete };
}

// Runs the tasks of one LLM source. run(task, attempt) returns rows, or {rejected: "reason"} when a generated
// text failed its checks; the task is then tried again (up to `attempts`) with a different attempt number.
// Returns {rows, rejected: {reason: count}, failed: number of tasks that produced nothing}.
export async function runTasks(tasks, { llm, attempts, label, run }) {
  const rejected = {};
  let done = 0;
  let failed = 0;
  const results = await mapConcurrent(tasks, llm.concurrency, async (task) => {
    let rows = [];
    for (let attempt = 0; attempt < attempts; attempt++) {
      const result = await run(task, attempt);
      if (!result.rejected) {
        rows = result;
        break;
      }
      rejected[result.rejected] = (rejected[result.rejected] || 0) + 1;
    }
    if (!rows.length) failed++;
    if (process.stdout.isTTY) process.stdout.write(`\r${label}: ${++done}/${tasks.length}`);
    return rows;
  });
  if (process.stdout.isTTY) process.stdout.write("\n");
  return { rows: results.flat(), rejected, failed };
}

// Runs fn(item) for all items with at most `limit` calls in flight. Results keep the order of the items.
export async function mapConcurrent(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;
  async function worker() {
    while (next < items.length) {
      const index = next++;
      results[index] = await fn(items[index], index);
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}
