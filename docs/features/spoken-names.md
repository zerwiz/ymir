# Spoken names: the house's words, heard right and spoken right

Rödd now understands the house's own words and says them properly. Its voice answers to **Vár**.

## Hearing

- The ear is given the words as a hint before it listens. Words with ö or œ are named twice, because once was not enough.
- A name the ear still writes another way is put back. "Honer" and "Honir" become Hœnir, "pers" becomes pull requests.
- A word that is also ordinary English, such as "pain", is only changed inside a phrase that shows what was meant.

## Speaking

- Kokoro is given the sounds of each hard name.
- Piper is given an English respelling.

## Adding a word

Add one tab-separated line to `bin/voice/house-names.tsv`: the word, the Piper respelling, the Kokoro sounds, and
the heard-as spellings. Machine names and people never go in that file. They go in your home, in
`hodd/identity/heard-as.tsv`, with the same columns. Restart the voice to take the change.

## Proving it

| What | Command |
|---|---|
| Every word, quick, no engine needed | `bash bin/voice/tests/test_house_names.sh` |
| Every word as real audio through the engine's ear | `<engine venv>/bin/python bin/voice/tests/test_house_names_live.py` |

The second command plays no sound and touches no running voice.

## CHANGE LOG

- **2026-12-14** — kvasir (errand rodd-is-his-voice): first written, from the Allfather's plan "every house name
  understood" (through Rödd) and Hœnir's list of the day's mishearings.
