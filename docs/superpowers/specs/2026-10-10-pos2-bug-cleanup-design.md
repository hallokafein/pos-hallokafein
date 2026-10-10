# POS2 Bug Cleanup Design

**Date:** 2026-10-10  
**Status:** Approved and implemented  
**Scope:** Targeted fixes in `apps/pos2`; no API/mobile behavior changes and no broad refactor.

## Goals

1. Make expiry status depend on calendar dates, so an ingredient expiring today is not marked expired merely because the current time is later than midnight.
2. Correct the BI card whose “Item Terjual” subtext currently displays today's revenue instead of an item count.
3. Reduce actionable `flutter analyze` informational findings in POS2 without changing established behavior or suppressing diagnostics.

## Design

- Compare the effective expiry date and current date after normalizing both to local calendar dates. Preserve the existing threshold labels: expired when the day difference is negative, warning for 0–3 days, and safe beyond that. Add focused model tests for today, yesterday, and the warning boundary.
- Compute today's item units from transaction lines and show that quantity under “Item Terjual”; preserve the total item count in the card's main value and use Indonesian unit wording. Add a widget-level regression test that distinguishes units from rupiah.
- Replace deprecated Flutter APIs with their supported equivalents, adopt super parameters and idiomatic unused callback parameters, and address the asynchronous BuildContext diagnostic using a lifecycle-safe pattern. Do not disable lints or alter financial/inventory calculations.
- Do not rename the `Hallo.Kafein` package in this cleanup: that requires a repository-wide import/package migration and is outside the safe narrow scope. If this remains the analyzer's only finding, report it explicitly rather than hiding it.

## Verification and acceptance

- POS2 format check on edited Dart files.
- `flutter analyze` for `apps/pos2`: no actionable API/lifecycle/style findings; one package-name info remains intentionally out of scope.
- `flutter test` for POS2, including the new expiry and BI regressions: passed (20 tests).
- `dart format --output=none --set-exit-if-changed` on edited Dart files: passed.
- API and mobile were not changed; their baseline tests/build/lint and analyzer/test checks passed before implementation, so they were not rerun afterward.

## Exclusions

No transaction-ID redesign, storage schema changes, historical BI aggregation changes, image-pipeline refactor, application-wide formatting, database/API changes, release, or deployment.
