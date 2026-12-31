# Comparison table — design specimen

Reference implementation of the *Ranked Data & Comparison Tables* section
of `DESIGN_SPEC.md`: sortable two-line headers, rank-tinted value pills,
hairline rows, mobile stacking, light and dark themes, lander and dashboard
densities.

`specimen.html` is self-contained vanilla HTML. Open it in a browser, or
point the Playwright harness at it to compare a change. The theme and
density toggles set `data-theme` / `data-density` on `<html>`; the tokens
in its `:root` block mirror `actionagent/frontend/tokens.css`.

The model names in the specimen are fictional and the figures are made up
to show the pattern. They are illustrative, not a benchmark of any real
model.

Under 600px the specimen does what the dashboard component does: the header
row hides (so there is no sorting at that width), and each row becomes its
identity line over a wrapping grid of pills, each labelled from its cell's
`data-label`.

## In the product

`product/` holds shots of the actionagent dashboard after the pattern landed
(`ComparisonTable`, `ValuePill` and `MetricStrip` in
`actionagent/frontend/components/dashboard/`), captured from the real
components in a Playwright harness against seeded example data, not a
booted app. The figures are synthetic: the model ids in the shots are the
harness's seed labels, and nothing shown is a measured result for any real
model. The shots were captured on 2026-10-22 and have not been re-captured
since, so later dashboard changes are not reflected.

| File | Shows |
| --- | --- |
| `01-scenario-suite.png` | Scenario run at the steps level: key-first rows with the prompt under them, one score pill per model, cost and time pills per scenario, the model comparison table under it |
| `02-scenario-suite-dark.png` | Same, dark theme |
| `03-scenario-expanded.png` | A scenario opened: each model's result card leads with a SCORE · TIME · TOKENS · COST strip |
| `04-leaderboard.png` | Evaluations page model leaderboard, rates as pills on the pass thresholds |
| `05-leaderboard-dark.png` | Same, dark theme |
| `06-metrics.png` | Metrics overview: each golden-signal tile's change vs the previous window is a ranked pill |
| `07-metrics-dark.png` | Same, dark theme |
| `08-home-top-agents.png` | Home overview: Top Agents as a sortable comparison table |
| `09-models-panel-phone.png` | The model comparison at 400px: rows stack to labelled pills |
| `10-scenario-tools-level.png` | The tools level: the row grows down, with tool calls, time, tokens and cost pills stacked per model |
| `11-scenario-steps-phone.png` | The steps level at 400px: prompt and score pills only |
