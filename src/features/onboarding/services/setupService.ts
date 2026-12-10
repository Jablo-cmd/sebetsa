import { supabase } from '@/lib/supabase';
import type { SetupCounts } from '@/features/onboarding/utils/setupSteps';

async function count(table: 'clients' | 'sites' | 'contracts' | 'employees' | 'profiles', tenantId: string, excludeProfileId?: string): Promise<number> {
  let q = supabase.from(table).select('id', { count: 'exact', head: true }).eq('tenant_id', tenantId);
  if (table === 'profiles' && excludeProfileId) q = q.neq('id', excludeProfileId);
  const { count: n, error } = await q;
  if (error) throw error;
  return n ?? 0;
}

/** Head-only counts (no rows transferred); row-level security still applies, so a count is what the caller may see. */
async function getCounts(tenantId: string, myProfileId: string): Promise<SetupCounts> {
  const [clients, sites, contracts, employees, otherUsers] = await Promise.all([
    count('clients', tenantId),
    count('sites', tenantId),
    count('contracts', tenantId),
    count('employees', tenantId),
    count('profiles', tenantId, myProfileId),
  ]);
  return { clients, sites, contracts, employees, otherUsers };
}

export const setupService = { getCounts };
