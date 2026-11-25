import { describe, it, expect } from 'vitest';
// @ts-expect-error node builtins are not in this browser tsconfig; vitest runs the file in node.
import { readFileSync } from 'node:fs';

/**
 * The token layer is where a11y fails silently: a ratio is fixed in one file and
 * a component can still lose the box. These assertions pin the numbers that
 * regressed, computed with the same formula the contrast checker uses.
 *
 * v6 (Ink and whitespace) removed the control box: a field is a line under its
 * value, a button is text. C (Quiet product) brings the box back for cards and
 * tables while keeping the control edge on the input's bottom border, so the
 * thing worth pinning is that a decorative rule never doubles as that edge.
 *
 *   --control-line light #667085: 4.97 on #ffffff, 4.68 on #f7f8fa
 *   --control-line dark  #98a2b3: 7.0 on #0c111d, 6.3 on #161b26
 *   --line / --line-strong: colours; --rule-ink / --rule-hair: 1px borders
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
    // C: rules are real again (a card is a 1px border), but the control edge
    // still has its own token. --line/--line-strong are colours, the two rule
    // tokens are whole borders built from them, and neither may stand in for
    // --control-line.
    expect(rawToken(':root', '--line')).toMatch(/^#[0-9a-f]{6}$/i);
    expect(rawToken(':root', '--line-strong')).toMatch(/^#[0-9a-f]{6}$/i);
    expect(rawToken(':root', '--rule-ink')).toBe('1px solid var(--line-strong)');
    expect(rawToken(':root', '--rule-hair')).toBe('1px solid var(--line)');
    expect(token(':root', '--control-line')).not.toBe(token(':root', '--line'));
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
