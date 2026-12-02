> **Kit source:** playbooks v1.4.0 - adapted 2026-12-02 - re-apply with: make upgrade-kit

# Test Discipline

> **The rule that matters:** a test that cannot fail is not a test. A test written *after* the
> implementation, to match it, proves nothing — it proves the code does what it does.
>
> This document says how tests are written, how you know they are real, and how to handle the two
> sources of expectations: a reference suite and the spec.
>
> Stack-specific test commands and tools live in the opt-in `stacks/<name>.md` adapter.

---

## 1. The order: red, green, refactor

**Every new test is seen failing before it is seen passing.** No exceptions.

The implementer must show you the failure output. If they cannot produce a failing test, they do
not understand the requirement — and that is exactly what you want to catch.

```
1. write the test
2. run it  →  IT MUST FAIL  →  show me the failure
3. write the implementation
4. run it  →  it passes
5. refactor
```

**Why step 2 is not optional:** a test that has never failed might be asserting nothing. You
cannot tell the difference by reading it — you can only tell by watching it fail.

---

## 2. Two kinds of expectation: ported and new

### 2.1 A ported test comes from an existing reference suite

When a reference implementation exists (a frozen tree, a previous stack, a shipped product),
its behaviour tests are **facts about the product**, not the new implementer's invention.

The risk is not "the implementer wrote a test to fit their code". The risk is the reverse: **they
wrote an implementation to fit a ported test.** Same failure mode, opposite direction. The
defence is the same — the test must be able to fail, and it must fail *for the right reason*.

```
1. port the test, expectations unchanged
2. run it against a deliberately wrong implementation  →  it must FAIL
3. implement the rule correctly                        →  it must PASS
4. record the mapping: rule → test → implementation    (docs/ownership-matrix.md)
```

**Step 2 is the check that the port is faithful.** If the test passes against wrong code, the
port lost something — usually a fixture, an edge case, or an ordering assumption.

### 2.2 When there is no reference test — write it from the spec

Then it is a **gap**, and it is filled from the **spec**, not from an implementation:

- the product contract — routes, events, vocabulary, auth model
- the data design — schema and constraints
- carried-forward invariants
- `docs/domain-glossary.md` — vocabulary and traps
- the UI reference — the actual shipped screens

A gap test is written **before** the implementation, from the spec, and it is the one you read
most carefully — because there is no frozen reference to check it against.

### 2.3 Record the honest split

Keep the split as a table in `docs/ownership-matrix.md` (project-owned). Do not put it in
`docs/test-discipline.md` — that file is kit-managed and `make upgrade-kit` overwrites it:

| | count | where from |
|---|---|---|
| Ported from a reference | n | expectations are pre-existing facts |
| New, written from the spec | n | encode decisions never made before |

**The new tests are the ones you must read most carefully.**

---

## 3. How you know a test is real

Four checks. The first is free; the third is the one that matters.

### 3.1 The red-first check (free)

Every test you have ever seen fail. If the implementer cannot show you a failure, it is not
testing anything.

### 3.2 The assertion check (free)

Open the test and count the assertions.

| Smell | Why it is a smell |
|---|---|
| **Zero assertions** | It asserts nothing. It passed because nothing failed. |
| **One assertion in a test with a name about several things** | The name promises more than it checks. |
| **Asserting the implementation** — "the query was called with X", "the field is Y" | A refactor breaks it without changing behaviour. Assert the **behaviour**. |
| **Asserting a constant** | Says nothing. |

A good test's name is a sentence, and the assertions are the evidence for that sentence.

### 3.3 The mutation check (the one that matters)

**Deliberately break the implementation and see whether a test catches it.**

For each rule you hand-write, break it **once**, on purpose:

| Rule | Break it like this | A good test must fail |
|---|---|---|
| *Example: the author is excluded from readers* | remove the exclusion check | ✓ |
| *Example: a time window is 5 minutes* | change it to 50 minutes | ✓ |
| *Example: empty inputs give empty output* | invert the empty guard | ✓ |
| *Example: writes are idempotent* | remove the upsert/uniqueness | ✓ |

**If no test fails, the rule is untested** — no matter how many tests exist for it.

This takes two minutes per rule, it is the single most convincing way to know your tests are
real, and — usefully — **it is a bug-finding exercise.** A surprising number of rules fail their
own mutation on the first try. That is the test suite earning its keep.

### 3.4 The coverage check (a floor, not a goal)

Run the stack's coverage command (see `stacks/<name>.md`) and read the uncovered lines.

**The rules layer should be at or near 100%** — it is pure, tiny, and every rule has a test.
Coverage elsewhere is less meaningful: what matters is that the *branches* in the rules layer are
covered, not that some adapter has 90%.

Ask of each uncovered line: **is this a rule nobody tested, or a defensive guard?**

---

## 4. Property tests, where the spec is an invariant

Some rules are not "this input gives this output" but "this always holds". Those deserve
property-based tests, because examples will not find the counterexample.

| Invariant | Property |
|---|---|
| An operation is idempotent | applying twice = applying once |
| An ordering is total | for any two items, exactly one is before the other |
| A window is monotonic | once closed, always closed |
| Visibility is a subset | `visible(u) ⊆ allowed(u)` for every input |
| A count never exceeds its total | `count ≤ total` for every case |
| A key is deterministic | `key(a,b) == key(b,a)` |

A property test generates inputs and checks the invariant. **The property is written from the
spec, and the generator is allowed to find the bug.**

You do not need property tests on day one. You need them for the 🔴 rules, once, because those are
the ones where a missed edge case is a security or data-loss bug.

---

## 5. Per-issue rules for tests

Every issue that adds or changes a test must satisfy all of these:

1. **The test was seen failing first**, and the failure output is in the issue note.
2. **The test's expectations came from the reference suite or the spec** — not from the
   implementation. If an expectation was written by looking at the code, that is a defect.
3. **A ported test was validated against a wrong implementation** (step 2 in §2.1).
4. **A new test names a rule**, and the rule is in the ownership matrix.
5. **The test asserts behaviour, not implementation.**
6. **Every 🔴 rule has been mutation-checked at least once**, and the result is recorded.
7. **No test is skipped** without a reason and an issue number.

---

## 6. What a good test file looks like

```
The module comment says what the rules ARE and where they came from.
The test names are sentences.
The table inside each test is the specification, in plain language.
```

Concretely:

- a header comment naming the rules and the spec section they came from
- test names that read as complete statements of behaviour
- one scenario per test, with a table of inputs/expected outputs where useful
- no assertions on internal fields, no assertions on which query ran

**That file is readable by a developer who does not know the language**, and it is the fastest way
to understand what the product does. Read the names first; the bodies second.
