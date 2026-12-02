// Main sessions hand searching and test runs to subagents, which start with a
// fresh context and return a short report; this keeps the main context, and
// so the slow model's per-token cost, small. The config takes grep, glob and
// list away from the main agents; this blocks the same work done through
// bash, with an instruction naming the subagent to use. Subagent sessions,
// which have a parent, are never blocked.

// Only the first command of each pipeline is checked: `git log | grep x`
// filters output the session already asked for.
const SEARCH =
  /^(rg|grep|egrep|fgrep|ag|ack|find|fd|tree|cat|head|tail|less|more|bat|awk|sed)\b|^ls\b.*\s-\w*R|^git\s+(grep|ls-files)\b/;
const CHECK = new RegExp(
  [
    String.raw`^(npm|pnpm|yarn|bun)\s+(run\s+)?(test|build|lint|check|typecheck|type-check|e2e)\b`,
    String.raw`^(npx|bunx|pnpm\s+exec|yarn\s+exec)\s+(vitest|jest|playwright|tsc|eslint|mocha|biome)\b`,
    String.raw`^(vitest|jest|playwright|tsc|eslint|mocha|pytest|mypy|ruff)\b`,
    String.raw`^python3?\s+-m\s+(pytest|unittest|mypy)\b`,
    String.raw`^cargo\s+(test|build|check|clippy|nextest)\b`,
    String.raw`^go\s+(test|build|vet)\b`,
    String.raw`^(flutter|dart)\s+(test|analyze)\b`,
    String.raw`^nix\s+(flake\s+check|build)\b`,
    String.raw`^make\s+(test|check|build)\b`,
  ].join("|"),
);
// Wrappers that run the real command as their argument.
const PREFIX = /^(?:\w+=\S*\s+|(?:time|env|nice|command)\s+|timeout\s+\S+\s+)*/;

type Kind = "search" | "check";

// Quoted text blanked so that separators inside quotes do not split commands.
function masked(cmd: string): string {
  return cmd.replace(/'[^']*'|"(?:\\.|[^"\\])*"/g, (q) => "_".repeat(q.length));
}

// Not exported: opencode calls every export of a plugin file as a plugin.
function classify(cmd: string): Kind | undefined {
  const shell = masked(cmd);
  let kind: Kind | undefined;
  for (const pipeline of shell.split(/&&|\|\||[;\n]/)) {
    const first = (pipeline.split("|")[0] ?? "").trim().replace(PREFIX, "");
    if (CHECK.test(first)) return "check";
    if (SEARCH.test(first)) kind = "search";
  }
  return kind;
}

function instruction(kind: Kind, cmd: string): string {
  if (kind === "check")
    return (
      "BLOCKED: tests, builds and checks run in the tester subagent, so their " +
      "output stays out of this conversation. Call task with subagent_type " +
      `tester and this prompt: ${cmd}`
    );
  return (
    "BLOCKED: this session does not search or print files itself. Call task " +
    "with subagent_type explore and one specific question, for example " +
    '"Where is X defined, and what calls it?". Before an edit, use read on ' +
    "just the lines explore points to."
  );
}

export const Delegate = async ({ client }: { client: any }) => {
  const isSubagent = new Map<string, boolean>();

  async function subagent(id: string): Promise<boolean> {
    const known = isSubagent.get(id);
    if (known !== undefined) return known;
    const res = await client.session.get({ path: { id } });
    if (!res.data) throw new Error(`session ${id} not found`);
    const child = !!res.data.parentID;
    isSubagent.set(id, child);
    return child;
  }

  return {
    "tool.execute.before": async (
      input: { tool: string; sessionID: string },
      output: { args: { command?: unknown } },
    ) => {
      if (input.tool !== "bash") return;
      const cmd = String(output.args?.command ?? "");
      const kind = classify(cmd);
      if (!kind) return;
      try {
        if (await subagent(input.sessionID)) return;
      } catch (error) {
        // Unknown session: let the command run rather than block a subagent.
        console.error(`delegate: ${error}`);
        return;
      }
      throw new Error(instruction(kind, cmd));
    },
  };
};
