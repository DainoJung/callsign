/** Starts new sessions through Orca, so they show up as tabs the user can open at the desk. */
export interface Launcher {
  launch(folder: string, prompt: string): Promise<{ ok: boolean; detail: string }>;
}

export class OrcaLauncher implements Launcher {
  constructor(private bin = process.env.CALLSIGN_ORCA_BIN ?? "orca") {}

  async launch(folder: string, prompt: string): Promise<{ ok: boolean; detail: string }> {
    const proc = Bun.spawn(
      [this.bin, "agent", "launch", "--agent", "claude", "--worktree", `path:${folder}`, "--prompt", prompt, "--json"],
      { stdout: "pipe", stderr: "pipe" },
    );
    const timer = setTimeout(() => proc.kill(), 60_000);
    const [out, err, code] = await Promise.all([
      new Response(proc.stdout).text(),
      new Response(proc.stderr).text(),
      proc.exited,
    ]);
    clearTimeout(timer);
    if (code !== 0) return { ok: false, detail: (err || out).trim().slice(0, 500) };
    try {
      const json = JSON.parse(out);
      if (json.ok === false) return { ok: false, detail: JSON.stringify(json.error ?? json).slice(0, 500) };
      return { ok: true, detail: json.result?.outcome?.kind ?? "launched" };
    } catch {
      return { ok: true, detail: out.trim().slice(0, 200) };
    }
  }
}
