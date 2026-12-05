import type { Language } from "./config";

export interface VoiceLines {
  task?: string;
  voice?: string;
}

const MAX_VOICE_CHARS = 280;
const MAX_TASK_CHARS = 48;

/**
 * Pulls the `Task:` and `Voice:` lines a session writes at the end of a turn (PLAN.md §5).
 * The last occurrence wins, so a quoted example earlier in the reply doesn't count.
 */
export function parseVoiceLines(message: string): VoiceLines {
  const out: VoiceLines = {};
  for (const raw of message.split(/\r?\n/)) {
    const line = raw.replace(/[*`]/g, "").replace(/^[\s>-]+/, "").trim();
    const task = /^task\s*:\s*(.+)$/i.exec(line);
    if (task) out.task = clip(stripMarkdown(task[1]!), MAX_TASK_CHARS);
    const voice = /^voice\s*:\s*(.+)$/i.exec(line);
    if (voice) out.voice = clip(stripMarkdown(voice[1]!), MAX_VOICE_CHARS);
  }
  return out;
}

/** When a turn has no voice line: the first couple of sentences, without markdown, code or paths. */
export function fallbackVoice(message: string): string {
  const prose = message
    .replace(/```[\s\S]*?```/g, " ")
    .split(/\r?\n/)
    .filter((l) => !/^\s*(\||#|task\s*:|voice\s*:)/i.test(l))
    .join(" ");
  const clean = stripMarkdown(prose)
    .replace(/(?:~|\.{0,2})\/[\w./-]+/g, "")
    .replace(/\s+/g, " ")
    .trim();
  const sentences = clean.match(/[^.!?。？！]+[.!?。？！]?/g) ?? [];
  let text = "";
  for (const s of sentences) {
    if ((text + s).length > 200 && text) break;
    text += s;
    if (text.split(/[.!?。？！]/).length > 2) break;
  }
  return clip(text.trim() || clean, MAX_VOICE_CHARS);
}

/** A task name seeded from the user's own words when an instruction is given by voice. */
/** Words a spoken task name shouldn't end on ("Render the coffee reel in", "Check two. Do"). */
const DANGLING = new Set(["a", "an", "the", "in", "on", "at", "to", "of", "for", "with", "and", "or", "but", "do", "please", "my", "your"]);

export function taskNameFrom(instruction: string): string {
  // The first sentence only, then at most five words, without a dangling small word at the end.
  const first = stripMarkdown(instruction).split(/(?<=[.!?])\s+/)[0] ?? "";
  const words = first.replace(/[.!?]+$/, "").split(/\s+/).filter(Boolean).slice(0, 5);
  while (words.length > 1 && DANGLING.has(words[words.length - 1]!.toLowerCase())) words.pop();
  const name = words.join(" ");
  return clip(name.charAt(0).toUpperCase() + name.slice(1), MAX_TASK_CHARS);
}

function stripMarkdown(s: string): string {
  return s
    .replace(/`([^`]*)`/g, "$1")
    .replace(/\*\*([^*]+)\*\*/g, "$1")
    .replace(/\*([^*]+)\*/g, "$1")
    .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
    .replace(/^#+\s*/gm, "")
    .trim();
}

function clip(s: string, max: number): string {
  if (s.length <= max) return s;
  const cut = s.slice(0, max - 1);
  const at = cut.lastIndexOf(" ");
  return (at > max * 0.6 ? cut.slice(0, at) : cut).trimEnd() + "…";
}

/** The instruction a session gets while away (once, at its start or its first prompt), so its turns end in lines made for the ear. */
export function voiceInstruction(language: Language): string {
  const example =
    language === "ko"
      ? "Task: 커피 릴스 렌더\nVoice: 시켜두신 커피 릴스 렌더 작업 끝났어요. 이제 올리는 것만 남았는데, 올려도 될까요?"
      : "Task: Coffee reel render\nVoice: The coffee reel render you asked for is done. Only the upload is left. Shall I upload it?";
  const lang = language === "ko" ? "Korean" : "English";
  return [
    "Callsign is on: the user may be away from the screen, hearing your replies through AirPods.",
    "End every reply with these two lines, exactly in this form, as the last lines:",
    "",
    example,
    "",
    "Rules:",
    "- `Task:` is this task's short name (2-5 words) in the user's own words. Keep it the same until the task changes.",
    `- \`Voice:\` is in ${lang}, at most 3 short sentences (about 40 words), polite and conversational, made to be heard.`,
    "- Order: which task (as the user would remember it), what happened, what's left, then one question if the user must decide, answerable in a few words.",
    "- No file names, paths, code, markdown, or numbers that only make sense on screen.",
    "- A message that starts with \"The user replied by voice:\" is the user's spoken answer to your last Voice line; act on it.",
  ].join("\n");
}

/** Told once to a session that was given the voice lines, at its first prompt after away is turned off. */
export function voiceOffNote(): string {
  return "Callsign is off: the user is back at the screen. Stop ending replies with the Task: and Voice: lines.";
}

/** Asked once, while away, of a turn that ended without a voice line. */
export function voiceOnlyRequest(language: Language): string {
  return [
    "Callsign: the user is away from the screen and will hear this turn through AirPods.",
    "Reply with only these two lines, nothing else:",
    "Task: <this task's short name, 2-5 words, in the user's own words>",
    `Voice: <in ${language === "ko" ? "Korean" : "English"}, at most 3 short sentences: which task, what happened, what's left, and one short question if the user must decide>`,
  ].join("\n");
}
