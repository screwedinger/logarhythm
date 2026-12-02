import assert from "node:assert/strict";
import { spawn } from "node:child_process";

const origin = "http://127.0.0.1:4317";
const server = spawn(process.execPath, ["node_modules/next/dist/bin/next", "start", "--hostname", "127.0.0.1", "--port", "4317"], { stdio: "inherit" });

try {
  let response;
  for (let attempt = 0; attempt < 60; attempt++) {
    if (server.exitCode !== null) throw new Error("Production server exited before responding");
    try {
      response = await fetch(origin + "/api/health", { signal: AbortSignal.timeout(2000) });
      break;
    } catch {
      await new Promise((resolve) => setTimeout(resolve, 1000));
    }
  }
  assert.ok(response, "Production server did not respond");
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { status: "ok" });
  const home = await fetch(origin, { signal: AbortSignal.timeout(10000) });
  assert.equal(home.status, 200);
  assert.match(await home.text(), /LogaRhythm/);
  console.log("Production HTTP smoke checks passed");
} finally {
  server.kill();
}
