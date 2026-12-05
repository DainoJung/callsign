import { describe, expect, test } from "bun:test";
import { fallbackVoice, parseVoiceLines, taskNameFrom, voiceInstruction } from "../src/voice";

describe("voice lines", () => {
  test("reads the Task and Voice lines at the end of a turn", () => {
    const msg = "Rendered it.\n\n| a | b |\n\nTask: Coffee reel render\nVoice: The coffee reel render you asked for is done. Shall I upload it?";
    expect(parseVoiceLines(msg)).toEqual({
      task: "Coffee reel render",
      voice: "The coffee reel render you asked for is done. Shall I upload it?",
    });
  });

  test("the last pair wins and markdown around them is dropped", () => {
    const msg = "Example:\nVoice: not this\n\n**Task:** `커피 릴스 렌더`\n**Voice:** 시켜두신 작업 끝났어요. 올려도 될까요?";
    expect(parseVoiceLines(msg)).toEqual({ task: "커피 릴스 렌더", voice: "시켜두신 작업 끝났어요. 올려도 될까요?" });
  });

  test("no lines: nothing parsed", () => {
    expect(parseVoiceLines("Just some text.")).toEqual({});
  });

  test("fallback keeps the first sentences without code, tables or paths", () => {
    const msg = "Done with the render in ~/Omni/runs/x.mp4. It looks right. Next I would upload it. Then more.\n```ts\ncode()\n```\n| t | x |";
    const v = fallbackVoice(msg);
    expect(v).toContain("Done with the render in");
    expect(v).not.toContain("~/Omni");
    expect(v).not.toContain("code()");
    expect(v).not.toContain("Then more");
  });

  test("long voice lines are clipped at a word", () => {
    const v = parseVoiceLines("Voice: " + "word ".repeat(100)).voice!;
    expect(v.length).toBeLessThanOrEqual(280);
    expect(v.endsWith("…")).toBe(true);
  });

  test("task names come from the user's own words", () => {
    expect(taskNameFrom("render the coffee reel in omni please now")).toBe("Render the coffee reel");
    expect(taskNameFrom("Callsign V5 check two. Do not change any files.")).toBe("Callsign V5 check two");
    expect(taskNameFrom("커피 릴스 렌더해줘")).toBe("커피 릴스 렌더해줘");
  });

  test("the instruction carries the example in the chosen language", () => {
    expect(voiceInstruction("ko")).toContain("시켜두신");
    expect(voiceInstruction("ko")).toContain("Korean");
    expect(voiceInstruction("en")).toContain("Shall I upload it?");
  });
});
