---
name: css-token-unit-pitfall
scope: coding
description: Pitfall when JS reads a CSS custom property with a time/length unit via getComputedStyle and parseFloat's the number. Lightning CSS (Astro/Vite default) rewrites `220ms` to `.22s`, so the same build returns a 1000x smaller number and animations silently become instant. Use when a "token-driven" duration/size works in dev but not in the production build, or when reviewing code that parses `--design-token` values.
metadata:
  opencode/autoinvoke: false
---

# CSS token units change between dev and prod

`getComputedStyle(el).getPropertyValue("--token")` returns the token's value **after** var substitution and **after** the CSS minifier touched it. Lightning CSS (the Astro/Vite optimizer) normalizes units:

```css
.theme { --kid-motion: 220ms; }
```

becomes in `dist/**/*.css`:

```css
.theme{--kid-motion:.22s}
```

So this code is correct in dev and wrong in prod:

```ts
const ms = Number.parseFloat(getComputedStyle(el).getPropertyValue("--kid-motion")); // 0.22
```

The animation gets `animationDuration: 0.22` (≈instant) and nothing throws.

## Rule

When a JS/TS API expects a number in a specific unit, parse the unit, never the bare number:

```ts
const readMs = (el: HTMLElement, token: string, fallback = 200): number => {
  const raw = getComputedStyle(el).getPropertyValue(token).trim();
  const value = Number.parseFloat(raw);
  if (!Number.isFinite(value)) return fallback;
  if (raw.endsWith("ms")) return value;
  if (raw.endsWith("s")) return value * 1000;
  return value; // unitless number already in target unit
};
```

Same trap for lengths: `parseFloat("1.5rem") === 1.5`, which is px only by accident. If you need px, either read the element's resolved property (`getComputedStyle(el).width`) or keep the arithmetic in CSS (`calc()`), not in JS.

## How to confirm

```bash
pnpm build
grep -ao -- "--kid-motion:[^;}]*" apps/web/dist/_astro/*.css apps/web/dist/*/index.html
```

If the minified value differs from the source (`220ms` → `.22s`, `0.9` → `.9`), any `parseFloat` on that token in prod sees a different number than in dev. Verify against the built asset, not `astro dev` — dev serves the source CSS unchanged.
