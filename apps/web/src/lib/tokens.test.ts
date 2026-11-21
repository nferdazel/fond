import { describe, it, expect } from 'vitest';
// @ts-expect-error node builtins are not in this browser tsconfig; vitest runs the file in node.
import { readFileSync } from 'node:fs';

/**
 * The token layer is where a11y fails silently: a ratio is fixed in one file and
 * a component can still lose the box. These assertions pin the two numbers that
 * regressed, computed with the same formula the contrast checker uses.
 *
 *   --control-line light #838b97: 3.44 on #ffffff, 3.21 on #f6f7f9, 3.04 on #eff1f4
 *   --control-line dark  #5f6a7b: 3.28 on #14171c, 3.05 on #1a1e24, 3.43 on #0f1216
 *   --line-strong  light #b9c0ca: 1.83 on #ffffff  (a rule, never a control edge)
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
    expect(token(':root', '--line-strong')).not.toBe(token(':root', '--control-line'));
    // And the shared button rule actually reads the control token.
    expect(css).toMatch(/min-height: 34px;[\s\S]{0,80}border: 1px solid var\(--control-line\)/);
  });
});
