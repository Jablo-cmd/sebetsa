import { afterEach, describe, expect, it, vi } from 'vitest';
import { reportError, setErrorReporter } from './errorReporting';

describe('reportError', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('sends the error and its context to the registered reporter', () => {
    const sink = vi.fn();
    setErrorReporter(sink);
    const err = new Error('boom');
    reportError(err, { source: 'test', extra: { route: '/x' } });
    expect(sink).toHaveBeenCalledWith(err, { source: 'test', extra: { route: '/x' } });
  });

  it('never throws when the reporter itself fails, and falls back to the console', () => {
    const consoleSpy = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    setErrorReporter(() => {
      throw new Error('reporter down');
    });
    expect(() => reportError(new Error('original'), { source: 'test' })).not.toThrow();
    expect(consoleSpy).toHaveBeenCalled();
  });
});
