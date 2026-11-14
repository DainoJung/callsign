import { expect, test } from "bun:test";
import { withCallsignHooks } from "../src/install-hooks";

const orca = { type: "command", command: "/Users/dain/.orca/agent-hooks/claude-hook.sh" };

test("adds Callsign's hooks beside existing ones, Stop as asyncRewake", () => {
  const out = withCallsignHooks({ theme: "dark", hooks: { Stop: [{ hooks: [orca] }] } }, "/h/callsign-hook.sh", true);
  expect(out.theme).toBe("dark");
  expect(out.hooks.Stop).toEqual([
    { hooks: [orca] },
    { hooks: [
      { type: "command", command: "/h/callsign-hook.sh event", timeout: 10 },
      { type: "command", command: "/h/callsign-hook.sh stop", asyncRewake: true },
    ] },
  ]);
  expect(out.hooks.SessionStart[0].hooks[0].command).toBe("/h/callsign-hook.sh event");
});

test("installing twice doesn't duplicate; uninstall leaves others untouched", () => {
  const once = withCallsignHooks({ hooks: { Stop: [{ hooks: [orca] }] } }, "/h/callsign-hook.sh", true);
  const twice = withCallsignHooks(once, "/h/callsign-hook.sh", true);
  expect(twice).toEqual(once);
  const removed = withCallsignHooks(twice, "/h/callsign-hook.sh", false);
  expect(removed).toEqual({ hooks: { Stop: [{ hooks: [orca] }] } });
});
