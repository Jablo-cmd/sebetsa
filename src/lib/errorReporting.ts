/**
 * Central error reporting.
 *
 * Every unexpected client-side failure (render errors caught by the error
 * boundary, uncaught exceptions, unhandled promise rejections) goes through
 * `reportError`. Today the only sink is the console. To send errors to a
 * tracking service, register one at start-up with `setErrorReporter` (for
 * example a Sentry wrapper) — no call site has to change.
 *
 * Never put personal data, tokens or request bodies in `context`.
 */

export interface ErrorContext {
  /** Where it was caught, e.g. "error-boundary" or "window.onerror". */
  source: string;
  /** Short non-sensitive hints, e.g. { route: "/attendance" }. */
  extra?: Record<string, string>;
}

export type ErrorReporter = (error: unknown, context: ErrorContext) => void;

const consoleReporter: ErrorReporter = (error, context) => {
  console.error(`[${context.source}]`, error, context.extra ?? '');
};

let reporter: ErrorReporter = consoleReporter;

export function setErrorReporter(next: ErrorReporter): void {
  reporter = next;
}

export function reportError(error: unknown, context: ErrorContext): void {
  try {
    reporter(error, context);
  } catch {
    // Reporting must never throw into the code path that is already failing.
    consoleReporter(error, context);
  }
}

/** Installs window-level handlers for errors no component caught. Returns an uninstall function. */
export function installGlobalErrorHandlers(target: Window = window): () => void {
  const onError = (event: ErrorEvent) => reportError(event.error ?? event.message, { source: 'window.onerror' });
  const onRejection = (event: PromiseRejectionEvent) =>
    reportError(event.reason, { source: 'unhandledrejection' });
  target.addEventListener('error', onError);
  target.addEventListener('unhandledrejection', onRejection);
  return () => {
    target.removeEventListener('error', onError);
    target.removeEventListener('unhandledrejection', onRejection);
  };
}
