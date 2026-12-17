# Bash asks every time; a yes is not a standing errand grant

**What was wrong.** A spoken yes for one bash command opened an errand grant (`errand='bash-…'`) that then let the
voice run further bash commands under the same errand without asking, and told the model the yes covered the errand.
The operator ruled that bash may not be used all the time: a yes for one command is not a standing permission.

**What changed.** In `bin/voice/voice_tools.py`, bash never rides a standing errand grant: `_new_under_grant` refuses
kind `bash`, confirming a bash command does not open an errand grant, `_tool_bash` no longer accepts a granted errand
without a fresh question, and the notes say the yes covered that one bash command only. Other hands keep the errand
grant. The active grant table in the home was cleared.

**Test.** `bin/voice/tests/test_voice_confirm_hearback.sh` — a follow-on bash command asks again, confirm without a
fresh question runs nothing, and another hand does not inherit a bash yes.
