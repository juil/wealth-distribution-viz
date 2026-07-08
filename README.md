# Wealth &amp; Income Distribution — US and the World

A single, self-contained interactive explainer comparing how **wealth** and
**income** are distributed across the bottom 50%, middle 40%, top 10% and top 1%
in seven geographies: the United States, United Kingdom, Russia, China, India,
Sub-Saharan Africa, and the world as a whole.

**[▶ View it live](https://juil.github.io/wealth-distribution-viz/)** — or open
[`index.html`](index.html) directly in any modern browser. No build step, no
dependencies, no network calls; everything (data, charts, styling) is inline.

## Preview

**The wealth ladder** — average wealth per adult by bracket, log scale, one line
per country (the interactive version toggles to bars, income, and other scales):

![The wealth ladder: average wealth per adult by bracket, log scale, seven countries](docs/wealth-ladder.png)

**Four brackets, one hundred percent** — each country's total wealth split across
the bottom 50%, middle 40%, top 10%, and top 1% (a subset of the top 10%):

![Four brackets, one hundred percent: 100% stacked bars of wealth share by country](docs/four-brackets.png)

**Wealth compared with income** — for each geography, the group's wealth share
(blue) against its income share (orange); the top 10% own more than they earn,
the bottom 50% earn more than they own:

![Dumbbell chart: wealth share vs. income share for the top 10% and bottom 50%](docs/wealth-vs-income.png)

## What's in it

- **The wealth ladder** — a line/bar chart of each group's *average dollars per
  adult* (or share %) by country, on linear, logarithmic, side-by-side, or
  overlay scales. Country chips isolate a single country.
- **Four brackets, one hundred percent** — 100% stacked bars with a
  wealth/income toggle.
- **Wealth compared with income** — dumbbell charts contrasting each group's
  wealth share against its income share.
- **Composition of wealth by bracket** — the typical asset mix at each rung.
- **Caveats &amp; method**, a full data table for accessibility, and sources.

Tooltips show absolute dollars (≈ per adult and group total) alongside the
percentage. Works in light and dark themes.

## Data &amp; sources

Distribution **shares** come from a single source for consistency — the
**[World Inequality Report 2022](https://wir2022.wid.world/executive-summary/) /
[WID.world](https://wid.world/world/)**, figures ≈2021. Shares are percentages of
total household **wealth** (net worth) or pre-tax national **income**.

The **absolute-dollar** context in the tooltips is *derived* by applying those
shares to external totals, and mixes sources deliberately:

- Total household wealth — **Credit Suisse Global Wealth Report 2022**
  (Sub-Saharan "Africa" uses a whole-continent ≈$2.1T private-wealth figure).
- National income — approximated by **nominal GDP (IMF / World Bank)**, 2021.
- Asset composition — informed by the US **Fed Survey of Consumer Finances / DFA**.

### Caveats

- **Derived dollar figures are order-of-magnitude, nominal USD** — they splice
  shares from one source onto totals from another. Treat them as rough magnitude,
  not precise values.
- **Top 1% is a subset of the top 10%**, not an additive bracket.
- **"Africa" = Sub-Saharan Africa** (WID regional aggregate); the dollar total is
  a whole-continent approximation.
- **WID vs. surveys** — WID adjusts for hidden top wealth, so its top shares run
  higher than survey-only estimates (e.g. UK top 10% ≈57% here vs. ONS ≈43%).
- **Verify against the primary sources before citing.**

## License

[MIT](LICENSE).
