# The finder's ranking half answers --help

**Component:** agents (pull request 1082, the batch's own red row)

## What was wrong

`bin/agents/skill_rank.py` arrived in the batch with no `--help`, so the `bin-help` gate row failed:
`no --help: bin/agents/skill_rank.py`.

## The fix

The help line is stamped by the gate's own writer, `bin/gates/help-line.py --write bin/agents/skill_rank.py`.

## Proof

```
python3 bin/agents/skill_rank.py --help               # prints the card line, exit 0
bash .agents/tests/skill-find-words.test.sh           # the finder still ranks
```
