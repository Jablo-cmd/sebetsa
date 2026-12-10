import { describe, expect, it } from 'vitest';
import { setupProgress, setupSteps } from '@/features/onboarding/utils/setupSteps';

const empty = { clients: 0, sites: 0, contracts: 0, employees: 0, otherUsers: 0 };

describe('setupSteps', () => {
  it('starts with nothing done, in a sensible order', () => {
    const steps = setupSteps(empty);
    expect(steps.map((s) => s.id)).toEqual(['clients', 'sites', 'contracts', 'employees', 'users']);
    expect(setupProgress(steps)).toEqual({ done: 0, total: 5, complete: false });
  });
  it('marks a step done once at least one record exists', () => {
    const steps = setupSteps({ ...empty, clients: 1, employees: 12 });
    expect(steps.filter((s) => s.done).map((s) => s.id)).toEqual(['clients', 'employees']);
  });
  it('is complete only when every step is done', () => {
    const steps = setupSteps({ clients: 1, sites: 2, contracts: 1, employees: 3, otherUsers: 1 });
    expect(setupProgress(steps).complete).toBe(true);
  });
  it('links every step to a real route', () => {
    for (const s of setupSteps(empty)) expect(s.to).toMatch(/^\//);
  });
});
