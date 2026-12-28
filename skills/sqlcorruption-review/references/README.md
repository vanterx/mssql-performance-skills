# sqlcorruption-review — Reference Index

## When to consult these references

The main `SKILL.md` contains all check triggers, severities, fixes and safety
rules needed to perform the analysis. These reference files provide deeper
context when you need:

- A detailed explanation of a specific check, with example messages and more
  than one fix option
- The T-SQL for a page restore, a tail-log backup, or an Agent alert
- The table that maps CHECKDB error numbers to damage classes
- The source of a rule, or an explanation of why sources disagree on it

Load a reference file when:

- A check fires and the user asks "what does this mean?" or "how do I fix it?"
- The user asks what an error number in CHECKDB output means
- The user quotes advice that conflicts with this skill, such as detaching a
  suspect database or checking only the secondary replica

## Reference files

### check-explanations.md

**When to load:** When a check fires and you need deeper context, or when the
user asks "explain check CR9", "how do I restore a page?", or asks for the
command that implements a fix.

**What it covers:** How to read CHECKDB output, an error-number table, then the
five-part explanation (What it means / How to spot it / Example / Fix options /
Related checks) for all 29 checks, and the Quick Reference table.

### community-practices.md

**When to load:** When the user asks where a rule comes from, why repair is the
last resort, how often to run CHECKDB, or why this skill disagrees with an
article they have read.

**What it covers:** The practitioner rules the checks encode, credited and
linked; six places where the sources disagree and which position this skill
takes; claims that Microsoft Learn does not document; and the source list with
dates and how far each source was checked.
