#!/usr/bin/env bash
# generated-unversioned — generated registers are built at release, never committed by a PR (plan 443).
if gu_base="$(nodelete_base)"; then
  gate generated-unversioned "generated registers are built at release, never committed by a PR (plan 443)" \
       bash "$ROOT/.githooks/generated-guard.sh" --check --base "$gu_base"
else
  gate generated-unversioned "generated registers are built at release, never committed by a PR (plan 443)" \
       bash "$ROOT/.githooks/generated-guard.sh" --check
fi
