import { describe, expect, it, vi } from "vitest";

import { loadWithSnapshot } from "@/lib/api";

describe("loadWithSnapshot", () => {
  it("shows saved data while the live request is still waiting", async () => {
    const apply = vi.fn();
    let answer!: (v: string) => void;
    const live = new Promise<string>((resolve) => (answer = resolve));
    const done = loadWithSnapshot(live, Promise.resolve("saved"), apply);
    await vi.waitFor(() => expect(apply).toHaveBeenCalledWith("saved"));
    answer("live");
    await done;
    expect(apply.mock.calls).toEqual([["saved"], ["live"]]);
  });

  it("never lets late saved data replace live data", async () => {
    const apply = vi.fn();
    let answer!: (v: string) => void;
    const saved = new Promise<string>((resolve) => (answer = resolve));
    await loadWithSnapshot(Promise.resolve("live"), saved, apply);
    answer("saved");
    await saved;
    expect(apply.mock.calls).toEqual([["live"]]);
  });

  it("keeps saved data when live fails, and throws when there is none", async () => {
    const apply = vi.fn();
    const fail = () => Promise.reject(new Error("down"));
    await loadWithSnapshot(fail(), Promise.resolve("saved"), apply);
    expect(apply.mock.calls).toEqual([["saved"]]);
    await expect(loadWithSnapshot(fail(), Promise.resolve(null), apply)).rejects.toThrow("down");
  });
});
