Rank-tinted value pill for comparison cells. Full pill, mono 700, tabular numerals; tint from the semantic soft/text pairs. Carries the formatted value and a visually hidden rank word, so colour is never the only signal.

\`\`\`jsx
<ValuePill rank="good">65.3%</ValuePill>      // success-soft / success-text
<ValuePill rank="mid">28m 31s</ValuePill>     // warning-soft / warning-text
<ValuePill rank="poor">$10.53</ValuePill>     // error-soft / error-text
<ValuePill rank="none">n/a</ValuePill>        // muted / text-cell
<ValuePill rank="good" size="marketing">0.92</ValuePill> // 10px 16px, 15px text
\`\`\`

Rendered as `<span class="aa-pill" data-rank="good">65.3%<span style="…visually hidden…"> best third</span></span>`. The hidden rank word (`best third`, `middle third`, `bottom third`) is an inline-styled span, not an `sr-only` class, and is left out when `rank="none"`. Select on `.aa-pill` and `data-rank`.

Sizes (`size` prop, default `product`): `mini` 3px 8px / 11px text, no min-width; `compact` 5px 11px / 12px, min-width 6ch; `product` 6px 12px / 13px, min-width 7ch; `marketing` 10px 16px / 15px, min-width 7ch. `ComparisonTable` picks the size from its `density`. Other props: `title`, `style`, `testId` (sets `data-testid`). Never used for status words (that is `Badge`) or inside the identity cell.

Shipped as `actionagent/frontend/components/dashboard/ValuePill.jsx` in the activeagent repo; that file is the source of truth if this note drifts.
