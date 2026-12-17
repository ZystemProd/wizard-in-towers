# Handoff notes

Each sub-agent writes one short note when it finishes, so the manager reads
20 lines instead of a whole diff. File name: `<yyyy-mm-dd>-<role>-<topic>.md`.
Delete or fold a note into `docs/SETUP.md` once the manager has merged it.

## Template

```
# <role>: <topic>
Branch/worktree: <name>
Status: done | partial | blocked

## Changed
- path — what and why (one line each)

## Verified
- command run → result. Say "not verified" for anything needing a human.

## Needs from manager (shared files)
- e.g. new GameEvents signal `shield_absorbed(unit, amount)`; Main.tscn node X

## Heads-up
- anything a neighbouring role must know (new signal, changed seam, new gap)
```
