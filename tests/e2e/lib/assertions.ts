export class AssertionError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'AssertionError';
  }
}

export function assert(condition: boolean, message: string): asserts condition {
  if (!condition) {
    throw new AssertionError(`Assertion Failed: ${message}`);
  }
}

export function assertEqual<T>(actual: T, expected: T, message?: string) {
  const msg = message ? `${message} - ` : '';
  if (actual !== expected) {
    throw new AssertionError(`${msg}Expected '${expected}' but got '${actual}'`);
  }
}

export function assertDeepEqual(actual: any, expected: any, message?: string) {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) {
    const msg = message ? `${message} - ` : '';
    throw new AssertionError(`${msg}Objects differ:\n  Actual:   ${a}\n  Expected: ${b}`);
  }
}

export function assertContains(text: string, substring: string, message?: string) {
  const msg = message ? `${message} - ` : '';
  if (!text || !text.includes(substring)) {
    throw new AssertionError(`${msg}Expected text to contain '${substring}', got '${text}'`);
  }
}

export function assertCloseTo(actual: number, expected: number, epsilon: number = 0.01, message?: string) {
  const msg = message ? `${message} - ` : '';
  if (Math.abs(actual - expected) > epsilon) {
    throw new AssertionError(`${msg}Expected ${actual} to be close to ${expected} (within ${epsilon})`);
  }
}
