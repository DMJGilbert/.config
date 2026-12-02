// Keeps `overnight` agent sessions moving while nobody is watching, and sends
// phone notifications. The agent ends each reply with a STATUS line; on
// CONTINUE this sends the next prompt, so the run stays one web session the
// user can open and read. Notifications go to the URL in the file named by
// OPENCODE_NOTIFY_URL_FILE (a Home Assistant webhook); without it they are off.

import { readFileSync } from "node:fs";

const AGENT = "overnight";
const MAX_CONTINUES = 40;
const STATUS = /^STATUS:\s*(CONTINUE|DONE|BLOCKED)\b/;

const CONTINUE_PROMPT =
  "Continue with the next unmarked item in the plan file.";
// opencode sends its step-limit instruction as a trailing assistant message,
// which Qwen's chat template turns into an empty reply; a user message works.
const EMPTY_PROMPT =
  "Your last reply was empty. Update the plan file's marks if needed, then " +
  "summarise what is done and what is left, and end with a STATUS line.";

type Part = { type: string; text?: string; synthetic?: boolean };
type Message = {
  info: {
    id: string;
    role: string;
    parentID?: string;
    summary?: unknown;
    finish?: string;
    agent?: string;
    providerID?: string;
    modelID?: string;
    error?: unknown;
  };
  parts: Part[];
};

function notifyUrl(): string | undefined {
  const file = process.env.OPENCODE_NOTIFY_URL_FILE;
  if (!file) return undefined;
  try {
    return readFileSync(file, "utf8").trim() || undefined;
  } catch (error) {
    console.error(`overnight: cannot read ${file}: ${error}`);
    return undefined;
  }
}

async function notify(title: string, message: string, urgent = false) {
  const url = notifyUrl();
  if (!url) return;
  try {
    const res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ title, message: message.slice(0, 500), urgent }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) console.error(`overnight: notify returned ${res.status}`);
  } catch (error) {
    console.error(`overnight: notify failed: ${error}`);
  }
}

function replyText(message: Message): string {
  return message.parts
    .filter((p) => p.type === "text" && !p.synthetic)
    .map((p) => p.text ?? "")
    .join("\n")
    .trim();
}

// Only the reply's last line counts, so an earlier STATUS quoted in a summary
// is ignored; markdown emphasis around it is tolerated.
function status(text: string): string | undefined {
  const last = text.split("\n").at(-1) ?? "";
  return STATUS.exec(last.replace(/[*_`]/g, "").trim())?.[1];
}

function summary(text: string): string {
  const lines = text.split("\n");
  if (status(text)) lines.pop();
  return lines.join("\n").trim().split("\n").slice(-6).join("\n");
}

function userText(message: Message | undefined): string {
  return message ? replyText(message) : "";
}

// opencode drops history only up to a compaction message whose summary
// finished. When a compaction is aborted and a new message arrives, opencode
// 1.19.5 attaches the retried summary to that plain message instead, so every
// later turn resends the whole history with the summary on top.
function orphanedSummary(messages: Message[]): string | undefined {
  const compactions = new Set(
    messages
      .filter(
        (m) =>
          m.info.role === "user" &&
          m.parts.some((p) => p.type === "compaction"),
      )
      .map((m) => m.info.id),
  );
  const summary = messages.findLast(
    (m) =>
      m.info.role === "assistant" &&
      m.info.summary === true &&
      m.info.finish &&
      !m.info.error,
  );
  if (!summary || compactions.has(summary.info.parentID ?? ""))
    return undefined;
  return summary.info.id;
}

export const Overnight = async ({ client }: { client: any }) => {
  const continues = new Map<string, number>();
  const nudged = new Set<string>();
  const reportedSummaries = new Set<string>();

  async function title(id: string): Promise<string> {
    const res = await client.session.get({ path: { id } });
    return res.data?.title ?? id;
  }

  async function send(id: string, last: Message, text: string) {
    await client.session.promptAsync({
      path: { id },
      body: {
        agent: AGENT,
        // Without it the prompt falls back to the default model, which makes
        // llama-swap unload the session's model.
        model: { providerID: last.info.providerID, modelID: last.info.modelID },
        parts: [{ type: "text", text }],
      },
    });
  }

  async function onIdle(id: string) {
    const res = await client.session.messages({ path: { id } });
    const messages: Message[] = res.data ?? [];
    const orphan = orphanedSummary(messages);
    if (orphan && !reportedSummaries.has(orphan)) {
      reportedSummaries.add(orphan);
      await notify(
        `Compaction kept full history: ${await title(id)}`,
        "Each turn now resends the whole history. Start a new session.",
        true,
      );
    }
    const last = messages.findLast((m) => m.info.role === "assistant");
    // Errors and aborts are reported by session.error; the user takes over.
    if (!last || last.info.agent !== AGENT || last.info.error) return;
    // The cap is per run: a message from the user starts a new one.
    const prompt = userText(messages.findLast((m) => m.info.role === "user"));
    if (prompt !== CONTINUE_PROMPT && prompt !== EMPTY_PROMPT)
      continues.delete(id);

    const text = replyText(last);
    const name = await title(id);
    if (!text) {
      if (nudged.has(id)) {
        await notify(`Stopped: ${name}`, "Two empty replies in a row.", true);
        return;
      }
      nudged.add(id);
      await send(id, last, EMPTY_PROMPT);
      return;
    }
    nudged.delete(id);

    const state = status(text);
    if (state !== "CONTINUE") continues.delete(id);
    if (state === "CONTINUE") {
      const count = (continues.get(id) ?? 0) + 1;
      if (count > MAX_CONTINUES) {
        await notify(
          `Paused: ${name}`,
          `Reached ${MAX_CONTINUES} continues.`,
          true,
        );
        return;
      }
      continues.set(id, count);
      await send(id, last, CONTINUE_PROMPT);
    } else if (state === "DONE") {
      await notify(`Done: ${name}`, summary(text));
    } else if (state === "BLOCKED") {
      await notify(`Blocked: ${name}`, summary(text), true);
    } else {
      await notify(`Stopped: ${name}`, `No STATUS line.\n${summary(text)}`);
    }
  }

  return {
    event: async ({ event }: { event: { type: string; properties: any } }) => {
      const p = event.properties;
      try {
        if (event.type === "session.idle") {
          await onIdle(p.sessionID);
        } else if (event.type === "session.error") {
          const error =
            p.error?.data?.message ?? p.error?.name ?? "unknown error";
          if (p.error?.name === "MessageAbortedError") return;
          const name = p.sessionID ? await title(p.sessionID) : "opencode";
          await notify(`Error: ${name}`, String(error), true);
        } else if (event.type === "permission.asked") {
          const name = await title(p.sessionID);
          await notify(
            `Needs approval: ${name}`,
            `${p.permission}: ${(p.patterns ?? []).join(", ")}`,
            true,
          );
        }
      } catch (error) {
        console.error(`overnight: ${event.type} handler failed: ${error}`);
      }
    },
  };
};
