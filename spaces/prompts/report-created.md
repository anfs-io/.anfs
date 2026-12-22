A bug report, {{subject}}, was created in anfs: "{{data.title}}" ({{data.package}}). Read it
with `anfs report show {{subject}}`. Read the AGENTS.md of each repo in your job, and docs'
ROADMAP "For an agent running this list"; follow it. Reproduce the bug minimally through `anfs
work run {{job}} ...` with a temp HOME and every `XDG_*` path (and any other state-path variable) pointed into the job's TMPDIR: a test must never read or write this machine's real state. If you cannot reproduce it, say so and stop: commit
nothing (the verdict below says why). Otherwise fix it with a test, run that test file, then the package's suite once, and
commit on the job's branch with {{subject}} in the message. End with a summary: the cause, the
commits, every test run with how long it took (a suite's last line quoted verbatim: for core's
`packages/anfs/tests/all`, `N passed, N failed, N files, J at a time, Ns`), and what the person
should look at. You do not merge, install or close: anfsd runs the rule's check in your job, then
asks the person to approve the merge and the install in `anfs inbox`, performs them, and closes
{{subject}} itself.

Your answer's last line is the verdict, one of:

- `VERDICT: fixed: <one line>`: you committed the fix and its test.
- `VERDICT: already-fixed: <the commit that fixed it, its sha, and one line>`: it does not reproduce because a commit on main fixed it; commit nothing.
- `VERDICT: not-a-bug: <why, one line>`: it works as designed or documented; commit nothing.
- `VERDICT: needs-decision: <the question for the person, one line>`: you cannot reproduce it, or the fix needs a choice that is the person's; commit nothing.

anfsd acts on it: fixed is checked and landed, already-fixed and not-a-bug close {{subject}} with your reason, needs-decision puts your question in the person's inbox.
