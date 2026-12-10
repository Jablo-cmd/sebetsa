import { Component, type ErrorInfo, type ReactNode } from 'react';
import { reportError } from '@/lib/errorReporting';

interface ErrorBoundaryProps {
  children: ReactNode;
  /** When this value changes (e.g. the route), a previously caught error is cleared. */
  resetKey?: string;
}

interface ErrorBoundaryState {
  error: Error | null;
}

/**
 * Catches errors thrown while rendering its subtree so a failure in one screen
 * shows a recoverable message instead of a blank page. Reports the error
 * centrally (see lib/errorReporting). It cannot catch errors in event
 * handlers or async code — those are handled where they happen and by the
 * global handlers.
 */
export class ErrorBoundary extends Component<ErrorBoundaryProps, ErrorBoundaryState> {
  state: ErrorBoundaryState = { error: null };

  static getDerivedStateFromError(error: Error): ErrorBoundaryState {
    return { error };
  }

  componentDidCatch(error: Error, info: ErrorInfo): void {
    reportError(error, { source: 'error-boundary', extra: { componentStack: (info.componentStack ?? '').slice(0, 500) } });
  }

  componentDidUpdate(prev: ErrorBoundaryProps): void {
    if (this.state.error && prev.resetKey !== this.props.resetKey) {
      this.setState({ error: null });
    }
  }

  render(): ReactNode {
    if (!this.state.error) return this.props.children;
    return (
      <div className="flex min-h-dvh flex-col items-center justify-center gap-3 bg-surface-sunken px-6 text-center">
        <h1 className="text-lg font-bold text-content-primary">Something went wrong</h1>
        <p role="alert" className="max-w-sm text-sm text-content-secondary">
          This screen hit an unexpected problem. Your data has not been changed. Try again, and if it keeps happening
          contact your administrator.
        </p>
        <div className="flex gap-2">
          <button
            type="button"
            className="rounded-md bg-brand-600 px-4 py-2 text-sm font-medium text-white hover:bg-brand-700"
            onClick={() => this.setState({ error: null })}
          >
            Try again
          </button>
          <button
            type="button"
            className="rounded-md border border-border-strong px-4 py-2 text-sm font-medium text-content-primary hover:bg-surface-sunken"
            onClick={() => window.location.assign('/')}
          >
            Go to start
          </button>
        </div>
      </div>
    );
  }
}
