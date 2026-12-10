import type { ReactElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { ErrorBoundary } from './ErrorBoundary';

describe('ErrorBoundary', () => {
  it('turns a thrown render error into state', () => {
    const err = new Error('render failed');
    expect(ErrorBoundary.getDerivedStateFromError(err)).toEqual({ error: err });
  });

  it('renders children when nothing failed', () => {
    const boundary = new ErrorBoundary({ children: 'ok-content' });
    expect(boundary.render()).toBe('ok-content');
  });

  it('renders a recovery screen, not a blank page, after a failure', () => {
    const boundary = new ErrorBoundary({ children: 'ok-content' });
    boundary.state = { error: new Error('x') };
    const html = renderToStaticMarkup(boundary.render() as ReactElement);
    expect(html).toContain('Something went wrong');
    expect(html).toContain('Try again');
    expect(html).not.toContain('ok-content');
    // The raw error message must not leak to users.
    expect(html).not.toContain('x</');
  });
});
