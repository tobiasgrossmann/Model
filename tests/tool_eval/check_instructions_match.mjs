// Verifies that the JS mirror of the tool instructions equals the Swift output.
// Usage: node tests/tool_eval/check_instructions_match.mjs
import { execFileSync } from "node:child_process";
import path from "node:path";
import { ROOT } from "../../src/util.mjs";
import { toolInstructions } from "../../src/app_format.mjs";

const swift = execFileSync(path.join(ROOT, "tests/swift/LlamaEngineHarness/run.sh"), [], {
  env: { ...process.env, HARNESS_PRINT_TOOLS: "1" },
  encoding: "utf8",
  stdio: ["ignore", "pipe", "ignore"],
});
// The compile step may print warnings to stdout in some setups: take the text from the protocol header on.
const start = swift.indexOf("TOOL USE PROTOCOL");
const swiftText = start >= 0 ? swift.slice(start) : swift;
const js = toolInstructions();

if (swiftText === js) {
  console.log("OK: JS tool instructions match the Swift output.");
} else {
  console.error("MISMATCH between Swift and JS tool instructions.\n--- swift ---\n" + swiftText + "\n--- js ---\n" + js);
  process.exit(1);
}
