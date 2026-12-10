export function money(amount: number, currency: string): string {
  try {
    return new Intl.NumberFormat(undefined, { style: 'currency', currency, maximumFractionDigits: 0 }).format(amount);
  } catch {
    return `${currency} ${amount.toFixed(0)}`;
  }
}

/** Plain comparison with the previous period. Returns null when there is nothing to compare against (never a made-up percentage). */
export function compare(current: number, previous: number): { text: string; direction: 'up' | 'down' | 'flat' } | null {
  if (previous === 0 && current === 0) return { text: 'no change', direction: 'flat' };
  if (previous === 0) return null;
  const pct = ((current - previous) / previous) * 100;
  if (Math.abs(pct) < 0.05) return { text: 'no change', direction: 'flat' };
  return { text: `${pct > 0 ? '+' : ''}${pct.toFixed(1)}% vs previous period`, direction: pct > 0 ? 'up' : 'down' };
}

export function isoDate(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export type RangeKey = '7d' | '30d' | '90d' | 'ytd' | '12m';

export const RANGE_LABELS: Record<RangeKey, string> = {
  '7d': 'Last 7 days',
  '30d': 'Last 30 days',
  '90d': 'Last 90 days',
  ytd: 'Year to date',
  '12m': 'Last 12 months',
};

export function rangeDates(key: RangeKey, today: Date = new Date()): { from: string; to: string } {
  const to = new Date(today.getFullYear(), today.getMonth(), today.getDate());
  const from = new Date(to);
  if (key === '7d') from.setDate(from.getDate() - 6);
  else if (key === '30d') from.setDate(from.getDate() - 29);
  else if (key === '90d') from.setDate(from.getDate() - 89);
  else if (key === 'ytd') {
    from.setMonth(0, 1);
  } else {
    from.setFullYear(from.getFullYear() - 1);
    from.setDate(from.getDate() + 1);
  }
  return { from: isoDate(from), to: isoDate(to) };
}
