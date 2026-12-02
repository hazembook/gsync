> **Kit source:** playbooks v1.4.0 - adapted 2026-12-02 - re-apply with: make upgrade-kit

# Review Playbook

> **Who this is for:** the person who owns a project and does not write every language in it.
> **What it is:** how to review, read and test a change without reading the whole codebase.
>
> The rule underneath everything: **you are reviewing *shape*, not correctness.** The compiler,
> the type system, the tests and the CI gates cover correctness. You cover the things a machine
> cannot judge — *is this the right change, in the right place, with the right risk*.
>
> Stack-specific commands and language idioms live in the opt-in `stacks/<name>.md` adapter.

---

## 1. The 5-minute loop

One change, one issue, five minutes:

```bash
<issue-tool> show <id>     # 1. what and why, in plain language
<issue-tool> notes <id>    # 2. the walkthrough + the 3 things worth your attention
git diff --stat HEAD~1     # 3. the shape: which areas, how many lines
make check                 # 4. every gate, one command
make test                  # 5. the behaviour
```

Then, and only then, open the diff and read it against the checklist in §4.

---

## 2. The four review channels

| Channel | What it tells you | Strength |
|---|---|---|
| **The issue note** | what changed and why, in plain language, written for you | ★★★★★ — your primary channel |
| **The gates** (`make check`) | whether it is correct, clean, safe, and free of leaked secrets | ★★★★★ |
| **The tests** (`make test`) | whether the behaviour still holds | ★★★★ |
| **The diff** | the actual change | ★★ — read it only where §3 says you must |

**You are not expected to read every language in the codebase.** You are expected to read a
*description* of a change and a *diffstat*, and to know which of three risk tiers it falls into.

---

## 3. What you must read, and what you can skip

A codebase splits into layers. Map your project's folders onto these layers once, then set your
reading intensity by layer.

| Layer | What lives there | You read it how |
|---|---|---|
| **Rules** | Pure logic: the product's decisions, no I/O | 🟢 **Skip**, except the authorization/policy entry points |
| **Use cases** | Orchestration, transactions, the "story" | 🟡 **Read the diff**, skim the code |
| **Data access** | Queries, repositories, generated code | 🟢 **Skip generated code**; read hand-written queries |
| **Adapters** | HTTP handlers, CLI commands, UI, external APIs | 🟡 **Read the diff** |
| **Concurrency** | Message hubs, workers, streams, fan-out | 🔴 **Read every line** |
| **Platform** | Database, filesystem, mail, logging, config loading | 🟡 **Read the diff** |
| **Wiring** | Bootstrapping, dependency injection, config structs | 🟢 **Skip** |

### 🔴 Read every line

1. **Auth, sessions, and the policy/authorization layer** — this is the security boundary. A
   wrong answer here is a security bug, and no test may cover the case you broke.
2. **Any schema migration** — the data outlives the code. Forward-only, additive.
3. **Anything concurrent** — the one place where the type system cannot help you and where a
   mistake is a 3am incident.
4. **Anything in `deploy/` or infrastructure** — you own this. Do not let it change without
   instruction.

### 🟢 Skip entirely

- Pure rules that are exhaustively tested
- Generated code (read the source it was generated from instead)
- Static assets and UI markup — reviewed as **screenshots** (§6), not as text
- Renames, wiring, plumbing, config

### The escalation rule

If you cannot explain the change in one sentence after reading the note and the diffstat, **ask
for the change to be explained again, differently.** That is not a failure — it means the note
was bad, and a bad note is a defect in the workflow, not in you. Reject the note and have it
rewritten before you review the code.

---

## 4. The checklist

Ten items. You are looking for shape, not for correctness.

- [ ] Right layer? (rules = pure · use cases = orchestration · data access = queries · adapters = I/O only)
- [ ] Is the rules layer still free of I/O? (no database, filesystem, clock or HTTP imports)
- [ ] Does every new entry point call the policy/authorization layer?
- [ ] Are new user-facing strings in a catalog? (no literals in templates or handlers)
- [ ] Is every new query parameterised? (no string-concatenated SQL)
- [ ] Are secrets only from config? (no literals, no committed `.env`)
- [ ] Does a schema change have a matching additive migration in the same diff?
- [ ] Do the new tests assert *behaviour*, not implementation?
- [ ] Is anything written to disk or network outside the configured roots?
- [ ] Does the public API change? (if yes, the API docs updated in the same diff)

**One extra:** does the image still build, and does it still run as non-root?

---

## 5. When a gate fails

The gates are the review. When one fails:

| Gate | What it means | What you do |
|---|---|---|
| Formatter | Not formatted | Implementer's problem. They must fix, not you. |
| Linter / type check | Style or correctness smell | Implementer's problem. |
| Test suite | A test failed | Read the test. Decide if the behaviour or the test is wrong. |
| Race/concurrency check | A data race was detected | **Stop.** A race is a real bug, not a flake. |
| Vulnerability scan | A known CVE in a dependency | Do not "fix" it by upgrading blindly. Ask what it does. |
| Secret scan | A secret was committed | **Stop.** Rotate it, then fix the leak. |
| Container build | The image is broken | Implementer's problem. |
| Migration apply | The migration is broken | **Stop.** Read it. You own the data. |

Stack-specific gate names and commands are in `stacks/<name>.md`.

**The rule:** you never fix a gate yourself. You send it back with the failure output. A gate
that fails is the system working.

---

## 6. Reviewing the UI without reading templates

UI changes are reviewed as **pictures**:

```bash
make shots    # capture the key screens, locales, and viewport sizes
```

Compare the images before and after. The acceptance bar is the one locked in the porting contract:
*same strings in every locale, same empty/loading/error states, same RTL behaviour.*

If a known string bug reappears, reject the change.

---

## 7. Reading the behaviour instead of the code

| Question | Command |
|---|---|
| Is it still working? | `make test` |
| What is in the database right now? | `<app> inspect db` |
| What is on disk? | `<app> inspect files` |
| Who is logged in? | `<app> inspect sessions` |
| What did the app just do? | `make logs` |
| Is the system healthy? | `make status` |
| Would a restore actually work? | `make drill` |

The drill prints expected vs. actual and **exits non-zero on a mismatch.** Its output is pasted
into the runbook — it is both a test and a document you can show anyone.

---

## 8. Emergency

| Situation | Do this |
|---|---|
| A bad change is live | `git revert <commit>` and redeploy. Migrations are forward-only: revert the *code*, not the schema. |
| The upgrade broke the app | The upgrade path takes a backup **before** migrating and prints how to roll back. Restore, redeploy the previous image. |
| The box is down | `make status` · `make logs` · check the datastore. |
| Data looks wrong | `make backup` **first**, then investigate. Never investigate on the only copy. |

---

## 9. The one habit that makes this work

**Have the implementer explain the diff back to you, in plain language, before you read it.**

> *"Adds `MarkRead(user, postID)`. It writes one row with an upsert so it is idempotent. It refuses
> if the author is the reader (the author-excluded rule from the spec). The new test covers that
> case. The only thing worth a second look is the conflict target — I used the pair of columns
> matching the unique index in the migration."*

That is a **five-minute review of a 200-line diff.** If the explanation is not clear, the note is
defective. Send it back.
