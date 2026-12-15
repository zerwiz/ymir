---
section: core-install-run-operate
---
| Record | **Generated registers are built, never committed by a PR** (`FEATURES.md`, `bin/**/INDEX.md`, the capability register) | They are ignored by git, built by `bin/engine/release.sh build` and CI, and marked `linguist-generated`; a pre-commit guard unstages a generated file if it was staged. The sources stay tracked and are what the gates judge (plan 443). | [One door for the registers](docs/features/one-door-for-the-registers.md) |
