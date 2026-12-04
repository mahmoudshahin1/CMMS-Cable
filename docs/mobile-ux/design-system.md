# CMMS Mobile — Design System Reference

Single-brand industrial UI system for **Energya Cables CMMS** (`mobile/lib/core/design/`). Light mode is the default; dark mode shares the exact same semantic roles and passes WCAG AA contrast checks (`test/design/cmms_colors_test.dart`).

---

## 1. Tokens (`lib/core/design/tokens.dart`)

### Spacing (`AppSpace`, 4 dp grid)
| Token | Value | Typical Use |
|---|---:|---|
| `xxs` | 4 dp | Icon-to-label gap inside compact badges |
| `xs` | 8 dp | Chip spacing, compact gaps |
| `sm` | 12 dp | Inner card padding, vertical gap between sibling fields |
| `md` | 16 dp | Screen horizontal padding, card padding, section gaps |
| `lg` | 20 dp | Major section separation |
| `xl` | 24 dp | Sheet top corners, empty-state spacing |
| `xxl` | 32 dp | Full-bleed vertical breathing room |

### Radii (`AppRadius`)
- `sm` = 8 dp (`smAll`) — code badges, small icon tiles
- `md` = 12 dp (`mdAll`) — inputs, buttons, nested banners
- `lg` = 16 dp (`lgAll`) — cards (`AppCard`, `StatTile`)
- `xl` = 24 dp (`xlAll`) — hero header bottom corners, `AppSheet` top corners, camera viewport
- `pill` = 999 dp (`pillAll`) — `StatusChip`, `PriorityChip`, `ChoiceChip`

### Elevation, Icons & Motion
- `AppElevation`: `none = 0`, `low = 1`, `raised = 3` (flat hairline industrial surfaces; avoid heavy coloured drop shadows).
- `AppIconSize`: `sm = 16`, `md = 20`, `lg = 24`.
- `AppDurations`: `fast = 150 ms`, `normal = 240 ms`, `slow = 360 ms`.

---

## 2. Semantic Colours (`lib/core/design/cmms_colors.dart`)

Accessed via `CmmsColors.of(context)` (`ThemeExtension<CmmsColors>`). Accent palettes were removed; the entire app uses one coherent Energya brand identity.

| Token | Light | Dark | Role |
|---|---|---|---|
| `bg` | `#F3F6FA` | `#091426` | Scaffold canvas |
| `surface` | `#FFFFFF` | `#102038` | Cards, sheets, compact headers |
| `surfaceAlt` | `#EAF0F7` | `#172C4A` | Input fills, muted chips, secondary tiles |
| `border` | `#D5DFEC` | `#274066` | 1 dp hairline borders and dividers |
| `ink` | `#0B1F3A` | `#F2F6FC` | Primary text (≥ 4.5:1 on `bg`/`surface`) |
| `inkMuted` | `#4B5E78` | `#A7B8D0` | Captions, metadata, secondary icons (≥ 4.5:1) |
| `brand` | `#0C4595` | `#38BDF8` | Primary interactive brand colour |
| `brandStrong` | `#082957` | `#0C4595` | Hero header gradient anchor |
| `accent` | `#D63B25` | `#F3634D` | Energya orange-red callout accent |
| `info` | `#026AA2` | `#38BDF8` | Informational status / secondary metrics |
| `success` | `#157A46` | `#34D399` | Running / approved / completed |
| `warning` | `#B45309` | `#FBBF24` | Idle / medium priority / waiting |
| `danger` | `#C81E1E` | `#F87171` | Breakdown / critical / reject / error |
| `onBrand` | `#FFFFFF` | `#071529` | Foreground ink on `brand`-filled controls |

---

## 3. Typography (`lib/core/design/app_typography.dart`)

Fonts are bundled offline under `assets/fonts/` (with `OFL.txt`; `google_fonts` runtime HTTP dependency removed):
- **Arabic (`ar`)**: `Cairo`
- **English (`en`)**: `Inter`

Six semantic styles via `AppText`:

| Accessor | Size | Weight | Line Height | Use |
|---|---:|---|---:|---|
| `AppText.display(ctx)` | 28 sp | Bold (700) | 1.25 | Hero KPI figures (e.g. OEE %) |
| `AppText.title(ctx)` | 20 sp | Bold (700) | 1.30 | Screen titles, sheet titles, stat values |
| `AppText.heading(ctx)` | 16 sp | Bold (700) | 1.35 | Section headers, card titles |
| `AppText.body(ctx)` | 15 sp | Regular (400) | 1.45 | Form inputs, descriptions, notes |
| `AppText.label(ctx)` | 13 sp | SemiBold (600) | 1.30 | Buttons, chips, tabs, field labels |
| `AppText.caption(ctx)` | 12 sp | Medium (500) | 1.35 | Timestamps, codes, helper text (`inkMuted`) |

Use `FontFeature.tabularFigures()` for live timers, KPI counters, and machine codes, and `textDirectionFor(text)` (`core/utils/bidi_text.dart`) for mixed Arabic/Latin names and codes in RTL.

---

## 4. Status & Priority Styles (`lib/core/design/status_styles.dart`)

Every domain enum maps to a unique `({Color fg, Color bg, IconData icon, String labelKey})` tuple in both light and dark themes (verified by `test/design/status_styles_test.dart`):
- `WoStatusStyle.of(status, brightness: ...)` — `open`, `assigned`, `inProgress`, `pendingParts`, `completed`, `testRun`, `closed`, `cancelled`
- `PriorityStyle.of(priority, brightness: ...)` — `low`, `medium`, `high`, `critical`
- `MachineStatusStyle.of(status, brightness: ...)` — `running`, `idle`, `downtimeMaintenance`, `downtimeProcess`, `underRepair` (unified `"قيد الإصلاح"` label)
- `TicketStatusStyle.of(status, brightness: ...)` — support ticket states

---

## 5. Core Components (`lib/core/design/components/`)

Every interactive component enforces a ≥ 48 dp touch target and exposes `Semantics`.

| Component | Variants / API | Do | Don't |
|---|---|---|---|
| `AppButton` | `.primary`, `.tonal`, `.outline`, `.danger`, `.text`; `large`, `expanded`, `fitLabel`, `loading` | Use one `.primary` per screen/sheet; set `fitLabel: true` in narrow 2-button bars. | Don't place two competing `.primary` buttons side by side. |
| `AppCard` | `outlined`, `filled`, `accentEdge` (`accentColor`) | Use `accentEdge` for status-coded list rows (machines, WOs). | Don't nest cards inside cards; use hairline `Divider`s inside a single card. |
| `ScreenHeader` | `.hero` (brand gradient + watermark) and `.compact` (surface + hairline border) | Use `.hero` on Homes, Analytics, Login; `.compact` on lists, forms, details, Settings, Support. Automatic back arrow appears when `ModalRoute.of(ctx)?.impliesAppBarDismissal` / `canPop` is true. | Don't pass a duplicate manual back button when `ScreenHeader` already renders one. |
| `StatTile` | `label`, `value`, `icon`, `tone`, `subtitle`, `onTap` | Wrap horizontal rows of `StatTile`s in `IntrinsicHeight`; pass `subtitle` for empty/contextual captions (e.g. `"لا توجد بيانات كافية"`). | Don't leave bare unexplained dashes when data is absent. |
| `StatusChip` / `PriorityChip` | `.workOrder`, `.machine`, `.ticket`, `compact` | Always pair colour + icon + text (never colour alone). | Don't put dark-tinted translucent chips directly over dark navy hero bands. |
| `SectionHeader` | `title`, `count`, `actionLabel`, `onAction` | Use for grouped form sections and home/list dividers. | Don't repeat full card wrappers around section headers. |
| `RecordRow` | 3-line max structured list row with `textDirectionFor` | Keep list cards scannable (ID/status, title, wrapped meta/assignee). | Don't clip assignees inside horizontal scrollers. |
| `KeyValueRow` | Auto-stacks label/value when narrow (`MediaQuery.sizeOf`, `IntrinsicHeight`-safe) | Use for WO detail & summary facts; places secondary codes under `value`. | Don't use `LayoutBuilder` inside `IntrinsicHeight` parents. |
| `StickyActionBar` | Pinned bottom bar with `primary` + optional `secondary` (2:3 flex) | Use as the single primary-action location on forms and detail screens. | Don't duplicate the same primary CTA in the scrollable body. |
| `AppSheet` / `showAppSheet` | Drag handle, title/subtitle, close `X`, scrollable body, pinned footer `actions`, keyboard-safe `viewInsets` | Use for all modal sheets (assign, parts, failure codes, completion, pending parts, reject, downtime, production, filters, unknown QR). | Don't build ad-hoc `showModalBottomSheet` containers without keyboard insets. |
| `SegmentedTabs` | `scrollable: false/true`, equal-width segments | Keep tab labels concise (1–2 words) so they never truncate at 360 dp Arabic. | Don't put multi-clause slash labels inside 2-column segments. |
| `AppSearchField` | Unified search input with clear button | Use in WO list, parts picker, failure-code picker. | Don't hand-roll unstyled `TextField` search bars. |
| `LoadingView` / `EmptyView` / `ErrorView` | Distinct skeleton/spinner, empty icon+copy, and error+`onRetry` | Always separate network/server errors from empty lists. | Don't show "No items" when a fetch failed. |

---

## 6. Debug Design Gallery

In debug builds, open **Settings → Design Gallery (Debug)** (`lib/core/design/gallery_screen.dart`) to preview all tokens, typography, status chips, and components in both light and dark modes. Covered by golden tests `test/goldens/components_{light,dark,ar_light}.png`.
