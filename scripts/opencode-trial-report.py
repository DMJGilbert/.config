#!/usr/bin/env python3
"""Summarise opencode sessions for tuning the opencode config and model choice.

Reads the terminal and web opencode databases read-only and prints Markdown:
per session, the model and agent, steps, context growth, step latency and
output speed, errors, failed tool calls, compactions, permission prompts and
the user's `#fb` feedback notes.

Usage: opencode-trial-report.py [--since YYYY-MM-DD] [--project NAME]
"""

import argparse
import collections
import datetime
import json
import os
import sqlite3
import statistics

DATABASES = {
    "terminal": "~/.local/share/opencode/opencode.db",
    "web": "~/.local/share/opencode-web/data/opencode/opencode.db",
}
FEEDBACK_TAG = "#fb"


def connect(path):
    db = sqlite3.connect(f"file:{os.path.expanduser(path)}?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    return db


def ms_to_iso(ms):
    local = datetime.datetime.fromtimestamp(ms / 1000, tz=datetime.UTC).astimezone()
    return local.strftime("%Y-%m-%d %H:%M")


def load(db, since_ms, project):
    sessions = db.execute(
        "select * from session where time_created >= ? order by time_created",
        (since_ms,),
    ).fetchall()
    for s in sessions:
        if project and project not in (s["directory"] or ""):
            continue
        messages = [
            {"id": m["id"], **json.loads(m["data"])}
            for m in db.execute(
                "select id, data from message where session_id = ? order by time_created",
                (s["id"],),
            )
        ]
        parts = [
            {"message_id": p["message_id"], **json.loads(p["data"])}
            for p in db.execute(
                "select message_id, data from part where session_id = ? order by time_created",
                (s["id"],),
            )
        ]
        yield s, messages, parts


def summarise(source, s, messages, parts):
    roles = {m["id"]: m.get("role") for m in messages}
    steps = [m for m in messages if m.get("role") == "assistant"]
    durations, speeds, inputs = [], [], []
    finishes, errors, agents, models = (collections.Counter() for _ in range(4))
    for m in steps:
        t, tok = m.get("time", {}), m.get("tokens", {})
        agents[m.get("agent") or m.get("mode") or "?"] += 1
        models[m.get("modelID") or "?"] += 1
        finishes[m.get("finish") or "unfinished"] += 1
        if m.get("error"):
            err = m["error"]
            reason = (
                (err.get("data", {}) or {}).get("message")
                or err.get("name")
                or str(err)
            )
            errors[reason[:120]] += 1
        if t.get("completed") and t.get("created"):
            secs = (t["completed"] - t["created"]) / 1000
            durations.append(secs)
            if tok.get("output") and secs > 0:
                speeds.append(tok["output"] / secs)
        if tok.get("input"):
            inputs.append(tok["input"] + (tok.get("cache", {}) or {}).get("read", 0))

    step_model = {m["id"]: m.get("modelID") or "?" for m in steps}
    per_model = collections.defaultdict(
        lambda: {"durations": [], "counts": collections.Counter(), "model_secs": 0.0}
    )
    # A step's time includes its tool calls (tests, a permission prompt left
    # waiting), which says nothing about the model's speed.
    tool_secs = collections.Counter()
    for p in parts:
        span = (p.get("state") or {}).get("time") or {}
        if p.get("type") == "tool" and span.get("start") and span.get("end"):
            tool_secs[p["message_id"]] += (span["end"] - span["start"]) / 1000
    for m in steps:
        model = step_model[m["id"]]
        counts = per_model[model]["counts"]
        counts["steps"] += 1
        tok = m.get("tokens", {})
        counts["input"] += tok.get("input") or 0
        counts["cache_read"] += (tok.get("cache", {}) or {}).get("read") or 0
        counts["output"] += tok.get("output") or 0
        t = m.get("time", {})
        if t.get("completed") and t.get("created"):
            secs = (t["completed"] - t["created"]) / 1000
            per_model[model]["durations"].append(secs)
            per_model[model]["model_secs"] += max(secs - tool_secs[m["id"]], 0)

    tools, tool_errors = collections.Counter(), collections.Counter()
    feedback, user_prompts, compactions = [], 0, 0
    for p in parts:
        kind = p.get("type")
        if kind == "tool":
            state = p.get("state", {})
            tools[p.get("tool")] += 1
            counts = per_model[step_model.get(p["message_id"], "?")]["counts"]
            counts[p.get("tool")] += 1
            if state.get("status") == "error":
                tool_errors[f"{p.get('tool')}: {str(state.get('error'))[:100]}"] += 1
                counts["tool_errors"] += 1
                if "BLOCKED" in str(state.get("error")):
                    counts["blocked"] += 1
        elif kind == "compaction":
            compactions += 1
        elif (
            kind == "text"
            and roles.get(p["message_id"]) == "user"
            and not p.get("synthetic")
        ):
            user_prompts += 1
            text = (p.get("text") or "").strip()
            if text.lower().startswith(FEEDBACK_TAG):
                feedback.append(text[len(FEEDBACK_TAG) :].strip()[:300])
    # One compaction leaves a compaction part and a summary message; take
    # whichever record exists rather than adding both.
    compactions = max(
        compactions,
        sum(1 for m in steps if m.get("summary") or m.get("agent") == "compaction"),
    )

    def pct(values, q):
        return (
            f"{statistics.quantiles(values, n=20, method='inclusive')[q]:.0f}"
            if len(values) >= 2
            else (f"{values[0]:.0f}" if values else "-")
        )

    lines = [
        f"### {s['title'] or s['id']} ({source}, {ms_to_iso(s['time_created'])})",
        "",
        f"- **Directory**: `{s['directory']}`; **models**: {dict(models)}; **agents**: {dict(agents)}",
        f"- **User prompts**: {user_prompts}; **model steps**: {len(steps)}; **finish**: {dict(finishes)}",
        f"- **Context per step (tokens)**: median {pct(inputs, 9)}, p95 {pct(inputs, 18)}, max {max(inputs) if inputs else '-'}",
        f"- **Step time (s)**: median {pct(durations, 9)}, p95 {pct(durations, 18)}, total {sum(durations) / 60:.1f} min",
        f"- **Output speed (tok/s, incl. prefill)**: median {pct(speeds, 9)}",
        f"- **Session tokens**: input {s['tokens_input']}, output {s['tokens_output']}, reasoning {s['tokens_reasoning']}, cache read {s['tokens_cache_read']}",
        f"- **Compactions**: {compactions}; **tools**: {dict(tools.most_common())}",
    ]
    if errors:
        lines.append(f"- **Step errors**: {dict(errors)}")
    if tool_errors:
        lines.append(
            "- **Failed tool calls**: "
            + "; ".join(f"{k} ×{v}" for k, v in tool_errors.most_common(8))
        )
    for note in feedback:
        lines.append(f"- **Feedback**: {note}")
    if models:
        main_model = models.most_common(1)[0][0]
        per_model[main_model]["counts"]["feedback"] += len(feedback)
        for model in per_model:
            per_model[model]["counts"]["sessions"] += 1
    return (
        lines,
        dict(per_model),
        {
            "steps": len(steps),
            "errors": sum(errors.values()),
            "tool_errors": sum(tool_errors.values()),
            "compactions": compactions,
            "feedback": len(feedback),
            "max_input": max(inputs) if inputs else 0,
        },
    )


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument(
        "--since",
        default="1970-01-01",
        help="only sessions created on or after this date",
    )
    ap.add_argument(
        "--project", default="", help="only sessions whose directory contains this text"
    )
    args = ap.parse_args()
    since_ms = int(datetime.datetime.fromisoformat(args.since).timestamp() * 1000)

    body, totals = [], collections.Counter()
    by_model = collections.defaultdict(
        lambda: {"durations": [], "counts": collections.Counter(), "model_secs": 0.0}
    )
    for source, path in DATABASES.items():
        if not os.path.exists(os.path.expanduser(path)):
            continue
        db = connect(path)
        permissions = collections.Counter(
            r["action"]
            for r in db.execute(
                "select action from permission where time_created >= ?", (since_ms,)
            )
        )
        for s, messages, parts in load(db, since_ms, args.project):
            lines, per_model, stats = summarise(source, s, messages, parts)
            body += lines + [""]
            for model, data in per_model.items():
                by_model[model]["durations"] += data["durations"]
                by_model[model]["counts"].update(data["counts"])
                by_model[model]["model_secs"] += data["model_secs"]
            peak = stats.pop("max_input")
            totals["max_input"] = max(totals["max_input"], peak)
            totals.update(stats)
            totals["sessions"] += 1
        if permissions:
            totals.update(
                {
                    f"permission {source} {k} (all projects)": v
                    for k, v in permissions.items()
                }
            )

    print(f"# opencode trial report (since {args.since})\n")
    print("## Totals\n")
    for key, value in sorted(totals.items()):
        print(f"- {key}: {value}")
    print("\n## By model\n")
    print(
        "Edit share is (edit + write) / (edit + write + bash): how often file"
        " changes go through the edit tools rather than the shell. Cache hit is"
        " the share of prompt tokens llama-server reused rather than"
        " re-prefilled. Output tok/s is output tokens over the model's share of"
        " step time (tool calls excluded, prefill included).\n"
    )
    print(
        "| Model | Sessions | Steps | Median step (s) | p90 step (s) | Output tok/s"
        " | Cache hit | Edit share | Blocked | Tool errors | Feedback |"
    )
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    for model, data in sorted(by_model.items()):
        c, d = data["counts"], sorted(data["durations"])
        edits = c["edit"] + c["write"]
        share = f"{edits / (edits + c['bash']):.0%}" if edits + c["bash"] else "-"
        median = f"{statistics.median(d):.0f}" if d else "-"
        p90 = f"{d[int(0.9 * (len(d) - 1))]:.0f}" if d else "-"
        secs = data["model_secs"]
        speed = f"{c['output'] / secs:.1f}" if secs else "-"
        prompt = c["input"] + c["cache_read"]
        hit = f"{c['cache_read'] / prompt:.0%}" if prompt else "-"
        print(
            f"| {model} | {c['sessions']} | {c['steps']} | {median} | {p90} | {speed}"
            f" | {hit} | {share} | {c['blocked']} | {c['tool_errors']} | {c['feedback']} |"
        )
    print("\n## Sessions\n")
    print("\n".join(body))


if __name__ == "__main__":
    main()
