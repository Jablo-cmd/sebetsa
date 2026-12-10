export interface SetupCounts {
  clients: number;
  sites: number;
  contracts: number;
  employees: number;
  /** Staff accounts other than the signed-in administrator. */
  otherUsers: number;
}

export interface SetupStep {
  id: 'clients' | 'sites' | 'contracts' | 'employees' | 'users';
  label: string;
  hint: string;
  to: string;
  done: boolean;
}

/** The ordered first-time setup path for a new organisation. Done means "has at least one", derived from real data, never stored. */
export function setupSteps(c: SetupCounts): SetupStep[] {
  return [
    { id: 'clients', label: 'Add your first client', hint: 'The companies you clean or look after.', to: '/clients', done: c.clients > 0 },
    { id: 'sites', label: 'Add a site', hint: 'The places your teams work at.', to: '/sites', done: c.sites > 0 },
    { id: 'contracts', label: 'Record a contract', hint: 'What you agreed to deliver, and where.', to: '/contracts', done: c.contracts > 0 },
    { id: 'employees', label: 'Add or import your employees', hint: 'One by one, or from a CSV file.', to: '/employees', done: c.employees > 0 },
    { id: 'users', label: 'Invite a manager or supervisor', hint: 'Give them a login with the right role.', to: '/users', done: c.otherUsers > 0 },
  ];
}

export function setupProgress(steps: SetupStep[]): { done: number; total: number; complete: boolean } {
  const done = steps.filter((s) => s.done).length;
  return { done, total: steps.length, complete: done === steps.length };
}
