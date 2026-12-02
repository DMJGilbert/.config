// Guard rails for small local models. A config `deny` makes opencode return an
// error listing the rules, which a small model reads as a puzzle and answers
// with a variant command; throwing here instead replaces that error with an
// instruction to stop or to use the right tool.

// git subcommands are matched on the command with quoted text blanked, so a
// search for "git commit" or a `jq '.n > 3'` filter is not mistaken for one.
const GIT = String.raw`\bgit\b(?:\s+-\S+(?:\s+\S+)?)*\s+`;
const HAND_BACK: [RegExp, string][] = [
  [new RegExp(`${GIT}commit\\b`), "The user makes all commits."],
  [
    new RegExp(`${GIT}(merge|rebase|cherry-pick)\\b`),
    "Merging, rebasing and cherry-picking are the user's call.",
  ],
  [
    new RegExp(`${GIT}push\\b[^|;&]*(\\s--force|\\s-f\\b|\\s\\+\\S)`),
    "Force-pushing is the user's call.",
  ],
  [
    /--(ours|theirs)\b/,
    "Resolving a conflict by discarding one side needs the user's judgement.",
  ],
];
// Checked on the raw command: a bypass can hide inside a quoted -c value.
const BYPASS = /no-gpg-sign|no-verify|gpgsign|hooksPath|GIT_CONFIG_/i;

// A command run through another shell or eval hides its real command inside
// quotes, so those are also checked with the quotes taken away.
const WRAPPER = /\b(?:ba|z|da)?sh\s+-\w*c\b|\beval\b/;
// The scratch allow rules trust the literal text $TMPDIR.
const TMPDIR_CHANGE = /\bTMPDIR\+?=|\bunset\b[^;&|]*\bTMPDIR\b/;

// Quoted text blanked to the same length, so a match in the result maps back
// to the same offsets in the raw command.
function masked(cmd: string): string {
  return cmd.replace(
    /'[^']*'|"(?:\\.|[^"\\])*"/g,
    (q) => q[0] + "_".repeat(q.length - 2) + q[q.length - 1],
  );
}

// A heredoc body is script text, not shell: its `x > 60` or `=>` would
// otherwise read as redirects.
function withoutHeredocBodies(cmd: string): string {
  const out: string[] = [];
  const pending: { delimiter: string; tabs: boolean }[] = [];
  const lines = cmd.split("\n");
  for (const [i, line] of lines.entries()) {
    const body = pending[0];
    if (body) {
      const end = body.tabs ? line.replace(/^\t+/, "") : line;
      if (end === body.delimiter) pending.shift();
      out.push("");
      continue;
    }
    // Masked with the shell lines before it and everything after, as a quoted
    // string can span lines.
    const offset = out.join("\n").length + (out.length > 0 ? 1 : 0);
    out.push(line);
    const shell = masked([...out, ...lines.slice(i + 1)].join("\n"));
    for (const m of line.matchAll(/(?<!<)<<(-?)\s*(['"]?)(\w+)\2/g)) {
      if (shell[offset + m.index] === "<")
        pending.push({ delimiter: m[3]!, tabs: m[1] === "-" });
    }
  }
  return out.join("\n");
}

// `cd "$TMPDIR" && … > out.txt`: with no later cd, a relative target that
// stays below the directory is scratch.
function startsInScratch(shell: string, cmd: string): boolean {
  const m = /^\s*cd\s+(\S+)\s*&&/.exec(cmd);
  if (!m || (shell.match(/\b(cd|pushd)\b/g) ?? []).length !== 1) return false;
  const dir = m[1]!.replace(/^["']|["']$/g, "");
  return /^\$\{?TMPDIR\}?(\/|$)/.test(dir)
    ? !dir.includes("..")
    : isScratch(`${dir}/`);
}

function redirectsToScratch(target: string, inScratch: boolean): boolean {
  return (
    /^(\/dev\/|&)/.test(target) ||
    /^["']?\/(private\/)?tmp\//.test(target) ||
    isScratch(target) ||
    (inScratch && /^["']?[\w.-]/.test(target) && !target.includes(".."))
  );
}

function writesFile(cmd: string): boolean {
  if (/\b(sed|perl)\b[^|;&]*\s-[a-zA-Z]*i/.test(masked(cmd))) return true;
  if (
    /\b(python3?|node|bun|deno|ruby)\b/.test(masked(cmd)) &&
    /\bopen\([^)]*,\s*['"][wax]|write_text\(|writeFileSync\(|appendFileSync\(/.test(
      cmd,
    )
  )
    return true;
  // Redirects (`>`, `>>`, `2>`, `&>`, `>|`) and tee: anything other than
  // /dev, fd duplication or scratch. Targets are read from the raw command.
  const script = withoutHeredocBodies(cmd);
  const shell = masked(script);
  const inScratch = startsInScratch(shell, script);
  const targets =
    /(?:\d+|&)?>>?\|?\s*([^\s|;&<>]+)|\btee\s+(?:-a\s+)?([^\s|;&<>]+)/dg;
  for (const m of shell.matchAll(targets)) {
    const [start, end] = m.indices![m[1] ? 1 : 2]!;
    if (!redirectsToScratch(script.slice(start, end), inScratch)) return true;
  }
  return false;
}

function isScratch(target: string): boolean {
  const path = target.replace(/^["']|["']$/g, "");
  const tmp = process.env.TMPDIR?.replace(/\/$/, "");
  return (
    path.startsWith("$TMPDIR/") ||
    path.startsWith("${TMPDIR}/") ||
    (!!tmp && path.startsWith(`${tmp}/`))
  );
}

// The permission config pre-approves `rm -rf` on scratch paths; that approval
// must not carry other targets or a path that climbs out of scratch.
function rmEscapesScratch(cmd: string): boolean {
  for (const segment of cmd.split(/&&|\|\||[;|&\n]/)) {
    const [name, ...args] = segment.trim().split(/\s+/);
    if (name !== "rm" || !args.some((a) => /^-[a-zA-Z]*[rR]/.test(a))) continue;
    const targets = args.filter((a) => !a.startsWith("-"));
    if (!targets.some(isScratch)) continue;
    if (!targets.every((t) => isScratch(t) && !t.includes(".."))) return true;
  }
  return false;
}

const blocked = new Map<string, number>();

export const Guard = async () => ({
  // The web server's password would let an agent drive its own server's API
  // (approve its own permission prompts, run /shell), so its shells and
  // terminals get it blanked.
  "shell.env": async (
    _input: unknown,
    output: { env: Record<string, string> },
  ) => {
    output.env.OPENCODE_SERVER_PASSWORD = "";
  },
  "tool.execute.before": async (
    input: { tool: string; sessionID: string },
    output: { args: { command?: unknown } },
  ) => {
    if (input.tool !== "bash") return;
    const cmd = String(output.args?.command ?? "");
    const count = (blocked.get(input.sessionID) ?? 0) + 1;

    const shell = masked(cmd);
    const inner = WRAPPER.test(shell) ? [cmd.replace(/['"]/g, " ")] : [];
    const handBack = BYPASS.test(cmd)
      ? "Commit signing and hooks are the user's controls and must not be bypassed."
      : HAND_BACK.find(([pattern]) =>
          [shell, ...inner].some((v) => pattern.test(v)),
        )?.[1];
    if (handBack) {
      blocked.set(input.sessionID, count);
      throw new Error(
        `BLOCKED. ${handBack} Do not try another command for this. ` +
          "Stop calling tools now and tell the user what is done and what is left for them.",
      );
    }
    if (TMPDIR_CHANGE.test(shell)) {
      blocked.set(input.sessionID, count);
      throw new Error(
        "BLOCKED: TMPDIR is fixed for this server. Do not set or unset it; use $TMPDIR as it is.",
      );
    }
    if (rmEscapesScratch(cmd)) {
      blocked.set(input.sessionID, count);
      throw new Error(
        'BLOCKED: delete scratch on its own, as rm -rf "$TMPDIR/<name>" with no ".." ' +
          "and no other paths. Deleting anything else needs the user's approval.",
      );
    }
    if ([cmd, ...inner].some(writesFile)) {
      blocked.set(input.sessionID, count);
      throw new Error(
        count >= 3
          ? "BLOCKED again. Stop calling tools and report to the user what you were trying to do."
          : "BLOCKED: bash must not create or change files. Use the read tool, then the edit " +
              "tool (or write for a new file). Scratch output may go to $TMPDIR. " +
              "Do not retry this through another shell command.",
      );
    }
  },
});
