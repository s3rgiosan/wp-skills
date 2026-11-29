# Security Fixes

What a `Fixed (verified)` row must show for a Critical, High or Medium security finding. Fabricated examples only.

---

## The proof ladder

A security fix is verified by five checks. The log's **Verified how** column lists, by number, the checks that ran and what each one showed.

| # | Check | Runs | What it shows |
|---|---|---|---|
| 1 | **Source re-trace.** Read source, sink and the new guard between them, the way the audit read the finding. Compare the fix with `wp-plugin-code-audit`'s `references/shared-conventions.md` → Writing a fix. | Always | The hole is closed in the code. |
| 2 | **Replay.** Send the probe from the finding's `Reproduced.` line to the fixed code, then to the frozen copy in the same session. Method: `wp-plugin-code-audit`'s `references/security-reproduction.md`. | When the finding has a `Reproduced.` line | The probe fails on the fix and still succeeds on the frozen copy, so the environment was able to show the hole. |
| 3 | **Variants.** Aim at what the fix might miss: another encoding of the payload, another caller of the same code, a lower role. | Always; on the local site when one exists, in source otherwise | The fix covers the class, not one payload. |
| 4 | **Stored data.** Decide whether rows written before the fix still hold a payload or a wrong value (a stored script, a corrupted record, a granted role). | When the vulnerable code wrote data | `stored data: none`, `cleanup needed`, or `cleaned (<how>)`. |
| 5 | **Feature check.** Run the legitimate flow as every role on the fix's `Access after fix:` line. | Always | Nobody who should keep access lost it. |

A row whose fix was not replayed says `verified in source only`, so nobody reads it as proven at runtime.

Example **Verified how** cell: `1 re-traced · 2 replayed (fails on fix, succeeds on frozen copy) · 3 REST and admin-ajax paths, Subscriber · 4 stored data: cleanup needed · 5 Editors and Administrators save forms`.
