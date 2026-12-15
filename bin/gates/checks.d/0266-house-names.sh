#!/usr/bin/env bash
# house-names — the house's words are heard right and spoken right, and the voice is Vár.
house_names_check() {
  bash "$ROOT/bin/voice/tests/test_house_names.sh" &&
  bash "$ROOT/bin/voice/tests/test_no_nanna.sh"
}
gate house-names "every house name is heard right and spoken right, and no shown voice string says Nanna" house_names_check
