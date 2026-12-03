# results/attempts-11-21/ — negative results

Four records, not three. The distinction between the last one and the first three matters, because only the first three
are **negative results**; the fourth is a **method that was abandoned**, not a bug that resisted reproduction.

| Row | Bug | Verdict | What it means |
|---|---|---|---|
| 1 | etcd#3593 | `NOT_REPRODUCED` | The patch fixes a fragility in the test itself (a `t.Fatal` inside a `time.AfterFunc` callback that never fires); 1–100 `-race` rounds produced no report |
| 2 | etcd#8183 | `NOT_REPRODUCED` | The field is only touched on one goroutine's path, so `-race` structurally cannot see it |
| 3 | etcd#3060 | `NOT_REPRODUCED` | The window is too narrow; 100 rounds never hit it |
| 4 | etcd#6278 (integration) | `METHOD_BLOCKED` | The **2016 integration framework** would not start even on the fixed side (`member.Launch` stalls), so the method was abandoned — not the bug. It was then reproduced with a real server + driver and is **counted** in the 24, see `code/cases/blocking/etcd-6278/` |

So `etcd#6278` appears in two places on purpose: as a `METHOD_BLOCKED` record here (documenting the abandoned route) and
as a reproduced blocking case under `code/cases/blocking/`. It is counted **once**, in the numerator.

The `log` column holds repository-root-relative paths (`results/attempts-11-21/logs/…`), so every row can be opened
directly from the repository root.
