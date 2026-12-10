import { describe, it, expect } from 'vitest';
import { NAV_MODEL, resolveNavForRole } from '@/features/rbac/constants/navigation';
import type { UserRole } from '@/features/auth/types/auth.types';

function labels(role: UserRole | null): string[] {
  return resolveNavForRole(role).flatMap((g) => g.items.map((i) => i.label));
}

describe('resolveNavForRole', () => {
  it('never renders an empty group', () => {
    for (const role of [
      'organization_administrator',
      'operations_manager',
      'hr_user',
      'employee',
      'client_user',
      null,
    ] as const) {
      for (const group of resolveNavForRole(role)) {
        expect(group.items.length).toBeGreaterThan(0);
      }
    }
  });

  it('gives every non-client role Dashboard, Notifications and My Profile', () => {
    for (const role of [
      'organization_administrator',
      'operations_manager',
      'regional_manager',
      'site_manager',
      'supervisor',
      'hr_user',
      'employee',
    ] as const) {
      const l = labels(role);
      expect(l).toContain('Dashboard');
      expect(l).toContain('Notifications');
      expect(l).toContain('My Profile');
    }
  });

  it('scopes the employee role to their own operational work only', () => {
    const l = labels('employee');
    expect(l).toEqual(expect.arrayContaining(['Schedule', 'My Schedule', 'Availability', 'Attendance']));
    for (const forbidden of [
      'Employees',
      'Teams',
      'Departments',
      'Positions',
      'Site Assignments',
      'Shift Definitions',
      'Users & Roles',
      'Organizations',
    ]) {
      expect(l).not.toContain(forbidden);
    }
  });

  it('scopes HR to workforce structure (not day-to-day operational assignment)', () => {
    const l = labels('hr_user');
    expect(l).toEqual(expect.arrayContaining(['Employees', 'Departments', 'Positions', 'Users & Roles']));
    expect(l).not.toContain('Organizations');
  });

  it('gives operational-tier roles (regional/site manager, supervisor) the Teams and Site Assignments nav', () => {
    for (const role of ['regional_manager', 'site_manager', 'supervisor'] as const) {
      const l = labels(role);
      expect(l).toEqual(expect.arrayContaining(['Teams', 'Site Assignments']));
    }
  });

  it('gives the organization administrator workforce + scheduling + attendance + admin navigation', () => {
    const l = labels('organization_administrator');
    expect(l).toEqual(
      expect.arrayContaining([
        'Employees',
        'Teams',
        'Departments',
        'Positions',
        'Site Assignments',
        'Schedule',
        'My Schedule',
        'Shift Definitions',
        'Availability',
        'Attendance',
        'Users & Roles',
      ]),
    );
  });

  it('hides Shift Definitions (scheduling.manage) from hr_user', () => {
    expect(labels('hr_user')).not.toContain('Shift Definitions');
  });

  it('gives org_structure.view holders the Regions/Clients/Sites/Contracts group', () => {
    for (const role of ['organization_administrator', 'operations_manager', 'regional_manager', 'site_manager'] as const) {
      const l = labels(role);
      expect(l).toEqual(expect.arrayContaining(['Regions', 'Clients', 'Sites', 'Contracts']));
    }
  });

  it('hides the org hierarchy from roles without org_structure.view', () => {
    for (const role of ['employee', 'client_user'] as const) {
      const l = labels(role);
      for (const forbidden of ['Regions', 'Clients', 'Sites', 'Contracts']) {
        expect(l).not.toContain(forbidden);
      }
    }
  });

  it('restricts Users & Roles to profile.manage_any holders', () => {
    expect(labels('organization_administrator')).toContain('Users & Roles');
    expect(labels('hr_user')).toContain('Users & Roles');
    for (const role of ['employee', 'client_user', 'supervisor'] as const) {
      expect(labels(role)).not.toContain('Users & Roles');
    }
  });

  it('restricts the customer and revenue sections to platform admins', () => {
    for (const label of ['Organisations', 'Onboarding', 'Analytics & Revenue']) {
      expect(labels('platform_administrator')).toContain(label);
      for (const role of ['organization_administrator', 'operations_manager', 'regional_manager', 'site_manager', 'supervisor', 'hr_user', 'employee', 'client_user'] as const) {
        expect(labels(role)).not.toContain(label);
      }
    }
  });

  it('shows Subscription & Billing only to the organisation administrator, never the platform owner or staff', () => {
    expect(labels('organization_administrator')).toContain('Subscription & Billing');
    for (const role of ['platform_administrator', 'operations_manager', 'regional_manager', 'site_manager', 'supervisor', 'hr_user', 'employee', 'client_user'] as const) {
      expect(labels(role)).not.toContain('Subscription & Billing');
    }
  });

  it('shows Reports & Analytics to report holders and not to employees or clients', () => {
    expect(labels('organization_administrator')).toContain('Reports & Analytics');
    expect(labels('supervisor')).toContain('Reports & Analytics');
    expect(labels('employee')).not.toContain('Reports & Analytics');
    expect(labels('client_user')).not.toContain('Reports & Analytics');
  });

  it('shows the platform owner no organization-level modules', () => {
    const l = labels('platform_administrator');
    for (const hidden of ['My Schedule', 'Notifications', 'Clients', 'Sites', 'Employees', 'Incidents', 'Users & Roles', 'Reports']) {
      expect(l).not.toContain(hidden);
    }
  });

  it('gives a client_user a minimal honest nav', () => {
    const l = labels('client_user');
    expect(l.sort()).toEqual(
      ['Dashboard', 'Client Portal', 'My Schedule', 'Notifications', 'Notification Preferences', 'My Profile'].sort(),
    );
  });

  it('every item in the model has a real destination path', () => {
    for (const group of NAV_MODEL) {
      for (const item of group.items) {
        expect(item.path).toMatch(/^\//);
      }
    }
  });
});
