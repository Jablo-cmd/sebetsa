import { supabase } from '@/lib/supabase';

export interface PortalSite {
  id: string;
  name: string;
  address: string | null;
  status: string;
}
export interface PortalContract {
  id: string;
  contractNumber: string;
  startDate: string;
  endDate: string | null;
  status: string;
}
export interface PortalSla {
  id: string;
  contractId: string;
  name: string;
  targetValue: number;
  thresholdOperator: 'gte' | 'lte';
  latestMeasured: number | null;
  latestPeriodEnd: string | null;
}

/**
 * Everything here is a plain read. The database (row-level security) already
 * limits a client_user to their own client's records, so no client id is passed
 * and none could widen the result. Nothing internal (staff, tasks, incidents,
 * attendance) is read.
 */
async function getSites(): Promise<PortalSite[]> {
  const { data, error } = await supabase.from('sites').select('id, name, address, status').order('name');
  if (error) throw error;
  return data.map((r) => ({ id: r.id, name: r.name, address: r.address, status: r.status }));
}

async function getContracts(): Promise<PortalContract[]> {
  const { data, error } = await supabase
    .from('contracts')
    .select('id, contract_number, start_date, end_date, status')
    .order('start_date', { ascending: false });
  if (error) throw error;
  return data.map((r) => ({
    id: r.id,
    contractNumber: r.contract_number,
    startDate: r.start_date,
    endDate: r.end_date,
    status: r.status,
  }));
}

async function getSlas(): Promise<PortalSla[]> {
  const { data: defs, error } = await supabase
    .from('sla_definitions')
    .select('id, contract_id, name, target_value, threshold_operator')
    .order('name');
  if (error) throw error;
  const { data: ms, error: mErr } = await supabase
    .from('sla_measurements')
    .select('sla_definition_id, measured_value, period_end, computed_at')
    .order('computed_at', { ascending: false });
  if (mErr) throw mErr;
  const latest = new Map<string, { value: number; periodEnd: string }>();
  for (const m of ms) {
    if (!latest.has(m.sla_definition_id)) latest.set(m.sla_definition_id, { value: Number(m.measured_value), periodEnd: m.period_end });
  }
  return defs.map((d) => ({
    id: d.id,
    contractId: d.contract_id,
    name: d.name,
    targetValue: Number(d.target_value),
    thresholdOperator: d.threshold_operator as 'gte' | 'lte',
    latestMeasured: latest.get(d.id)?.value ?? null,
    latestPeriodEnd: latest.get(d.id)?.periodEnd ?? null,
  }));
}

export const clientPortalService = { getSites, getContracts, getSlas };
