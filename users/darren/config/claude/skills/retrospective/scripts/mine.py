#!/usr/bin/env python3
"""Mine Claude Code transcripts for config usage and friction.

Usage: mine.py <out-dir> [--projects ~/.claude/projects] [--config ~/.claude]

Writes counts.json and samples.json to <out-dir> and prints a summary.
Counts are per tool call or tool result; a pattern counter counts result
records, so treat the numbers as relative weights, not exact event counts.
"""

import argparse
import collections
import glob
import json
import os
import re

FRICTION = {
    "zsh_nomatch": "(eval):1: no matches found",
    "zsh_equals": "(eval):1: == not found",
    "alias_dust": "Like du but more intuitive",
    "alias_bat": "[bat error]",
    "alias_eza": "eza:",
    "not_read_first": "File has not been read yet",
    "edit_no_match": "String to replace not found",
    "tool_unavailable": "is not available in this session",
    "obsidian_down": "port=27123",
    "obsidian_patch_version": "Markdown-Patch-Version",
    "classifier_denied": "auto mode classifier",
    "user_rejected": "doesn't want to proceed",
}
CORRECTION = re.compile(
    r"^(no[ ,.!]|don'?t|dont|stop|why (did|are|is)|wrong|that'?s not|i said|instead|you (should|didn|forgot|missed))",
    re.IGNORECASE,
)


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return " ".join(
            text_of(b.get("content"))
            if b.get("type") == "tool_result"
            else b.get("text", "")
            for b in content
            if isinstance(b, dict)
        )
    return ""


def project_of(path):
    parts = path.split(os.sep)
    i = parts.index("subagents") - 2 if "subagents" in parts else -2
    return parts[i]


def read_lines(path):
    with open(path, errors="replace") as fh:
        yield from fh


def mine(projects):
    C = collections.defaultdict(collections.Counter)
    S = collections.defaultdict(list)
    files = glob.glob(f"{projects}/*/*.jsonl")
    subs = glob.glob(f"{projects}/*/*/subagents/*.jsonl")
    C["scope"]["sessions"] = len(files)
    C["scope"]["subagent_transcripts"] = len(subs)
    for path in files + subs:
        is_sub = path in subs
        proj = project_of(path)[-30:]
        tool_inputs = {}
        for line in read_lines(path):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            kind = d.get("type")
            if kind == "assistant":
                msg = d.get("message", {})
                C["model"][("sub:" if is_sub else "main:") + str(msg.get("model"))] += 1
                for b in msg.get("content") or []:
                    if not isinstance(b, dict) or b.get("type") != "tool_use":
                        continue
                    name, inp = b["name"], b.get("input", {})
                    tool_inputs[b["id"]] = (name, inp)
                    C["tools_sub" if is_sub else "tools"][name] += 1
                    if name.startswith("mcp__"):
                        C["mcp_server"][name.split("__")[1]] += 1
                    if name == "Skill":
                        C["skill"][inp.get("skill")] += 1
                    if name in ("Agent", "Task"):
                        C["agent_type|model"][
                            f"{inp.get('subagent_type')}|{inp.get('model')}"
                        ] += 1
                    if name == "Workflow":
                        C["workflow"][inp.get("name") or "inline"] += 1
                    if name == "Bash":
                        cmd = inp.get("command", "")
                        if re.search(
                            r"\b(until|while)\b.*\bdo\b.*\bsleep\b", cmd, re.DOTALL
                        ) or re.search(r"(^|[;&|]\s*)sleep \d", cmd):
                            bg = "bg" if inp.get("run_in_background") else "fg"
                            C["polling"][("sub:" if is_sub else "main:") + bg] += 1
            elif kind == "user":
                content = d.get("message", {}).get("content")
                for b in content if isinstance(content, list) else []:
                    if not (isinstance(b, dict) and b.get("type") == "tool_result"):
                        continue
                    name, inp = tool_inputs.get(b.get("tool_use_id"), ("?", {}))
                    s = text_of(b.get("content"))
                    for key, pat in FRICTION.items():
                        if pat in s:
                            C["friction"][key] += 1
                            if len(S[key]) < 5:
                                S[key].append(
                                    f"{proj} | {str(inp.get('command') or inp)[:150]} => {s[:200]}"
                                )
                    for host in re.findall(r"deny network-outbound ([\w.\-]+):", s):
                        C["sandbox_denied_host"][host] += 1
                    m = re.search(r"PreToolUse:\w+ hook error: (.{0,60})", s)
                    if m:
                        C["pretooluse_denials"][m.group(1)] += 1
                    m = re.search(r"Reason: \[([^\]]+)\]", s)
                    if m and "classifier" in s:
                        C["classifier_reason"][m.group(1)] += 1
                    if b.get("is_error"):
                        C["tool_errors"][name] += 1
                if not is_sub and not d.get("isMeta"):
                    raw = str(content)
                    for cmd in re.findall(
                        r"<command-name>/?([^<]+)</command-name>", raw
                    ):
                        C["slash"][cmd] += 1
                    s = content if isinstance(content, str) else ""
                    if s and not s.startswith("<") and CORRECTION.match(s.strip()):
                        C["user"]["corrections"] += 1
                        S["corrections"].append(f"{proj} | {s[:250]}")
                    if "[Request interrupted" in raw:
                        C["user"]["interrupts"] += 1
            elif kind == "attachment":
                a = d.get("attachment", {})
                t = a.get("type")
                if t == "nested_memory":
                    C["rule_injections"][os.path.basename(a.get("path", ""))] += 1
                elif t == "hook_cancelled":
                    C["hook_timeouts"][
                        f"{a.get('hookName')}@{a.get('timeoutMs')}ms"
                    ] += 1
                elif t and t.startswith("hook_") and t != "hook_additional_context":
                    C["hook_events"][f"{a.get('hookName')}:{t}"] += 1
            elif kind == "system":
                st = d.get("subtype")
                if st == "stop_hook_summary":
                    C["stop_hook"]["runs"] += 1
                    C["stop_hook"]["blocked_with_errors"] += bool(d.get("hookErrors"))
                    for h in d.get("hookInfos", []):
                        C["stop_hook"]["over_30s"] += h.get("durationMs", 0) > 30000
                elif st == "compact_boundary":
                    C["compactions"][d.get("compactMetadata", {}).get("trigger")] += 1
    return C, S


def configured(config):
    """What the deployed config offers, for the used-vs-configured diff."""
    names = lambda pattern: sorted(
        os.path.splitext(os.path.basename(p.rstrip("/")))[0] for p in glob.glob(pattern)
    )
    out = {
        "agents": names(f"{config}/agents/*.md"),
        "skills": names(f"{config}/skills/*/"),
        "rules": names(f"{config}/rules/*.md"),
        "workflows": names(f"{config}/workflows/*.js"),
    }
    try:
        with open(f"{config}/settings.json") as fh:
            settings = json.load(fh)
        out["mcp_servers"] = settings.get("enabledMcpjsonServers", [])
        out["plugins"] = [
            p for p, on in settings.get("enabledPlugins", {}).items() if on
        ]
    except (OSError, ValueError):
        pass
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--projects", default=os.path.expanduser("~/.claude/projects"))
    ap.add_argument("--config", default=os.path.expanduser("~/.claude"))
    args = ap.parse_args()
    C, S = mine(args.projects)
    cfg = configured(args.config)
    used = {
        "agents": {k.split("|")[0] for k in C["agent_type|model"]},
        "skills": set(C["skill"]) | set(C["slash"]),
        "rules": {os.path.splitext(k)[0] for k in C["rule_injections"]},
        "workflows": set(C["workflow"]),
        "mcp_servers": set(C["mcp_server"]),
    }
    unused = {
        k: [x for x in cfg.get(k, []) if x not in used.get(k, set())] for k in used
    }
    os.makedirs(args.out, exist_ok=True)
    with open(f"{args.out}/counts.json", "w") as fh:
        json.dump({k: dict(v.most_common()) for k, v in C.items()}, fh, indent=1)
    with open(f"{args.out}/samples.json", "w") as fh:
        json.dump(S, fh, indent=1)
    for k, v in C.items():
        print(f"## {k}: {dict(v.most_common(25))}")
    print(f"## configured: {cfg}")
    print(
        f"## configured but unused directly (agents may still run inside workflows): {unused}"
    )


if __name__ == "__main__":
    main()
