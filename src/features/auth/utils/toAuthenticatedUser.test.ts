import { describe, expect, it } from 'vitest';
import type { User } from '@supabase/supabase-js';
import { toAuthenticatedUser } from '@/features/auth/utils/toAuthenticatedUser';

const base = { id: 'u1', aud: 'authenticated', created_at: '', app_metadata: {}, user_metadata: {} } as User;

describe('toAuthenticatedUser', () => {
  it('reads role and tenant from app_metadata only', () => {
    const u = toAuthenticatedUser({
      ...base,
      email: 'a@b.test',
      email_confirmed_at: '2026-01-01',
      app_metadata: { role: 'site_manager', tenant_id: 't1' },
      user_metadata: { role: 'platform_administrator', tenant_id: 'evil' },
    });
    expect(u).toEqual({ id: 'u1', email: 'a@b.test', emailVerified: true, role: 'site_manager', tenantId: 't1' });
  });
  it('rejects unknown roles and non-string tenant ids', () => {
    const u = toAuthenticatedUser({ ...base, app_metadata: { role: 'superuser', tenant_id: 5 } });
    expect(u.role).toBeNull();
    expect(u.tenantId).toBeNull();
    expect(u.emailVerified).toBe(false);
    expect(u.email).toBeNull();
  });
});
