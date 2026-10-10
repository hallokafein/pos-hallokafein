# Mobile Sales Report Visual Refresh

**Date:** 2026-10-10  
**Status:** Approved; UI implementation complete  
**Scope:** Presentation-only refresh of the sales report in `apps/mobile`, primarily `BusinessIntelligenceScreen` and its sales-report widgets in `queue_history_screen.dart`.

## Goal

Make the server-backed sales report feel like a considered, readable sales ledger for a neighborhood coffee shop rather than a generic dashboard. Retain the existing information, report requests, period behavior, export actions, interactive trend selection, role-based redaction, accessibility, and error/retry behavior.

## Visual direction: “Buku kas kedai”

- Palette: paper `#F4F0E7`, warm paper surface `#FBF9F3`, ink `#292A25`, espresso `#4B3328`, terracotta `#A95638`, muted sage `#66735C`, and existing danger/success semantics for status. The current app-wide green theme remains unchanged; apply this direction locally to the sales report only.
- Typography: restrained ledger-like serif for the lead financial figure/section title if an already available system face can be used; use existing sans-serif app typography for labels, data, and controls. Add no font/network dependency.
- Layout: clear report masthead, compact period controls kept easy to reach, a strong server-total figure, concise subordinate transaction/payment summaries, a bounded trend area, then ranked menu rows with typographic rank and quantity. Owner financial analysis follows in a distinct, clearly labeled section; Barista continues to see only already-approved data.
- Signature: ledger cues—subtle paper tone, hairline rules, restrained terracotta marks—rather than gratuitous card grids, gradients, decorative charts, or marketing copy. Existing layout should continue to work on phones and tablets.

## Constraints and compatibility

- UI-only: no changes to API routes or DTOs, report aggregation, fields, request parameters, selected-period state, exports, Owner checks, or financial/operational semantics.
- Preserve existing `ValueKey`s and accessibility semantics relied on by tests and assistive technology; add/update tests only for presentation assertions where necessary.
- Reuse `AppPalette`, `buildAppTheme`, existing Flutter widgets, and system fonts; no new dependencies.
- Keep error, empty, loading, partial-quality, and QRIS caveat content and interactions intact.

## Verification

- `dart format` and `flutter analyze` for `apps/mobile`.
- Run `flutter test test/sales_report_test.dart` plus related widget coverage.
- Preview on a narrow phone viewport and a tablet-sized viewport; inspect screenshots for overflow, contrast, legibility, and preservation of role separation. Verify period filter, Owner export affordance, trend selection, error retry, and Barista-safe view remain present.
- No API or database deployment is part of this change.
