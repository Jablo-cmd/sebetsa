export type SlaStatus = 'meeting' | 'missed' | 'no_data';

export interface SlaTarget {
  targetValue: number;
  thresholdOperator: 'gte' | 'lte';
}

/** Plain status of an SLA from its latest measurement. No measurement means "no data", never a pass. */
export function slaStatus(def: SlaTarget, latestMeasured: number | null): SlaStatus {
  if (latestMeasured === null) return 'no_data';
  const ok = def.thresholdOperator === 'gte' ? latestMeasured >= def.targetValue : latestMeasured <= def.targetValue;
  return ok ? 'meeting' : 'missed';
}

export function describeTarget(def: SlaTarget): string {
  return `${def.thresholdOperator === 'gte' ? 'at least' : 'at most'} ${def.targetValue}`;
}
