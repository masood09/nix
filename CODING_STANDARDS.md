# Coding Standards

Rules for reviewing a change, read by the code review. Deliberately not pointed
to from `AGENTS.md`: reviewing standards cost context in every task, and an
agent writing code needs the style and validation rules there instead.

## Check every claim about behaviour

Check each claim about behaviour — in a comment, in documentation, or in a
commit message — against the code or against command output before accepting
it. That includes claims copied from a ticket, a spec, or a decision record: an
untested premise that lands in documentation becomes documentation, so re-test
it here rather than trusting where it came from.

Look hardest at "always", "never", "nothing" and "cannot". Absolute wording is
where an overclaim hides, and there is usually a case that breaks it: a guard
that only holds on one platform, config that stays in place when a service is
disabled, a check that inspects less than it says it inspects, or a comparison
that only covers the values it was set up to collect.

Where a claim cannot be checked here — it needs a live host, a deploy, or a
judgement call — say what is unverified instead of asserting it. Naming the
limit of what was checked is worth more than a confident claim that later turns
out false.

Judging whether a claim is true takes judgement, so this stays a written rule.
Anything that can be checked mechanically belongs in a check that `just
preflight` or `just test` runs, not in this file.
