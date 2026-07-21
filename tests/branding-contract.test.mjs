import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

function files(directory) {
  return readdirSync(directory).flatMap((entry) => {
    const path = join(directory, entry);
    if (
      entry === "node_modules" ||
      entry === ".git" ||
      entry === "master-requirements.md"
    )
      return [];
    return statSync(path).isDirectory() ? files(path) : [path];
  });
}

test("product identity is Trafexa throughout implementation", () => {
  const content = files(new URL("../", import.meta.url).pathname)
    .filter((path) => /\.(md|json|ts|tsx|sql|toml|yaml|css)$/.test(path))
    .map((path) => readFileSync(path, "utf8"))
    .join("\n");
  assert.match(content, /Trafexa/);
  assert.doesNotMatch(content, /produktnamn\.com/i);
});
