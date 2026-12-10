import { describe, expect, it } from 'vitest';
import { canAssignRole, canManageUser, canManageUsers } from '@/features/users/utils/userPermissions';
import { ASSIGNABLE_ROLES } from '@/features/users/types/user.types';
import { createUserSchema } from '@/features/users/schemas/createUserSchema';
import { organizationCreateSchema } from '@/features/tenant/schemas/organizationCreateSchema';

describe('user permissions', () => {
  it('only admins may assign roles, and never to platform_administrator', () => {
    expect(canAssignRole('organization_administrator', 'employee', null)).toBe(true);
    expect(canAssignRole('platform_administrator', 'employee', null)).toBe(true);
    for (const role of ['operations_manager', 'site_manager', 'supervisor', 'hr_user', 'employee', 'client_user', null] as const) {
      expect(canAssignRole(role, 'employee', null)).toBe(false);
    }
    expect(ASSIGNABLE_ROLES as readonly string[]).not.toContain('platform_administrator');
  });
  it('employees and clients cannot manage users', () => {
    expect(canManageUsers('employee')).toBe(false);
    expect(canManageUsers('client_user')).toBe(false);
    expect(canManageUsers(null)).toBe(false);
  });
  it('an actor cannot manage a more senior target', () => {
    if (canManageUsers('hr_user')) expect(canManageUser('hr_user', 'organization_administrator')).toBe(false);
    expect(canManageUser('organization_administrator', 'employee')).toBe(true);
  });
});

describe('user and organisation schemas', () => {
  it('create user rejects roles outside the assignable set', () => {
    const base = { firstName: 'A', lastName: 'B', email: 'a@b.test' };
    expect(createUserSchema.safeParse({ ...base, role: 'platform_administrator' }).success).toBe(false);
    expect(createUserSchema.safeParse({ ...base, role: 'employee' }).success).toBe(true);
  });
  it('organisation needs a name of 2+ characters and a known status', () => {
    expect(organizationCreateSchema.safeParse({ name: ' a ', status: 'active' }).success).toBe(false);
    expect(organizationCreateSchema.safeParse({ name: 'Acme', status: 'deleted' }).success).toBe(false);
    expect(organizationCreateSchema.safeParse({ name: 'Acme', status: 'active' }).success).toBe(true);
  });
});
