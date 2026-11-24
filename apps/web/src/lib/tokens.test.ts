import { describe, it, expect } from 'vitest';
// @ts-expect-error node builtins are not in this browser tsconfig; vitest runs the file in node.
import { readFileSync } from 'node:fs';

/**
 * The token layer is where a11y fails silently: a ratio is fixed in one file and
 * a component can still lose the box. These assertions pin the numbers that
 * regressed, computed with the same formula the contrast checker uses.
 *
 * v6 (Ink and whitespace) removed the control box: a field is a line under its
 * value, a button is text. So the two things worth pinning changed with it —
 * the boundary is now the input's bottom border, and every decorative rule is
 * `0 none`. The old assertions (a #hex --line-strong, a 1px button border) would
 * have required re-adding the box the design deleted.
 *
 *   --control-line light #8f8880: 3.50 on #ffffff, 3.38 on #fbfbfa, 3.18 on #f4f4f2
 *   --control-line dark  #756f66: 3.71 on #141413, 3.93 on #0c0c0b, 3.50 on #1a1a18
 *   --line / --line-strong: `0 none` — a rule, never a control edge
 */
const css = readFileSync('src/app.css', 'utf8');

function luminance(hex: string): number {
  const c = hex.replace('#', '');
  const channels = [0, 2, 4].map((i) => {
    const v = parseInt(c.slice(i, i + 2), 16) / 255;
    return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
}

function ratio(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const scope = (selector: string): string => {
  const start = css.indexOf(selector);
  expect(start, `${selector} must exist in app.css`).toBeGreaterThan(-1);
  return css.slice(start, css.indexOf('}', start));
};

const token = (selector: string, name: string): string => {
  const m = scope(selector).match(new RegExp(`${name}:\\s*(#[0-9a-f]{6})`, 'i'));
  expect(m, `${name} must be declared in ${selector}`).not.toBeNull();
  return m![1];
};

const rawToken = (selector: string, name: string): string => {
  const m = scope(selector).match(new RegExp(`${name}:\\s*([^;]+);`));
  expect(m, `${name} must be declared in ${selector}`).not.toBeNull();
  return m![1].trim();
};

describe('design tokens: control boundaries', () => {
  it('light: --control-line clears 3:1 on every surface a control sits on', () => {
    const line = token(':root', '--control-line');
    for (const surface of ['--surface', '--surface-2', '--canvas']) {
      expect(ratio(line, token(':root', surface)), `${line} on ${surface}`).toBeGreaterThanOrEqual(
        3
      );
    }
  });

  it('dark: --control-line clears 3:1 on every surface a control sits on', () => {
    const dark = "[data-theme='dark']";
    const line = token(dark, '--control-line');
    for (const surface of ['--surface', '--surface-2', '--canvas']) {
      expect(ratio(line, token(dark, surface)), `${line} on ${surface}`).toBeGreaterThanOrEqual(3);
    }
  });

  it('keeps --line-strong separate, so a rule never becomes a control edge again', () => {
    // v6: every decorative rule draws nothing, and only --control-line may
    // carry a control boundary. A #hex here would quietly reintroduce a border.
    for (const rule of ['--line', '--line-strong', '--rule-ink', '--rule-hair']) {
      expect(rawToken(':root', rule), `${rule} must be 0 none`).toBe('0 none');
    }
    expect(token(':root', '--control-line')).not.toBe(token(':root', '--surface'));
  });

  it('the field boundary is the input underline, not a button box', () => {
    // The control boundary lives on the input's bottom border (v6 §6.3).
    expect(css).toMatch(/border-bottom: 1px solid var\(--control-line\)/);
    // And the shared button rule draws no box at all.
    const button = css.slice(css.indexOf('button {'), css.indexOf('button:hover'));
    expect(button).toMatch(/min-height: 34px;/);
    expect(button).not.toMatch(/border:\s*1px solid/);
  });
});
