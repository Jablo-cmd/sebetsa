import { Link } from 'react-router-dom';
import type { KpiCard, Tone } from '@/features/ownerDashboard/utils/cards';

const VALUE_TONE: Record<Tone, string> = { neutral: 'text-content-primary', warning: 'text-warning-600', danger: 'text-danger-600' };
const EDGE_TONE: Record<Tone, string> = { neutral: 'border-border', warning: 'border-warning-500/50', danger: 'border-danger-500/60' };

export function KpiGrid({ cards, loading }: { cards: KpiCard[] | null; loading: boolean }) {
  if (!cards) {
    return (
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4" aria-busy={loading}>
        {Array.from({ length: 8 }, (_, i) => (
          <div key={i} className="h-28 animate-pulse rounded-card border border-border bg-surface-sunken" aria-hidden="true" />
        ))}
      </div>
    );
  }
  return (
    <ul className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4" aria-label="Key figures">
      {cards.map((c) => (
        <li key={c.key}>
          <Link
            to={c.to}
            className={`focus-ring flex h-full flex-col gap-1.5 rounded-card border bg-surface-raised px-4 py-3.5 transition-all hover:-translate-y-0.5 hover:shadow-float ${EDGE_TONE[c.tone]}`}
          >
            <span className="text-xs font-medium text-content-secondary">{c.label}</span>
            <span className={`font-display text-3xl font-semibold leading-none tracking-tight ${VALUE_TONE[c.tone]}`}>{c.value}</span>
            <span className="text-xs text-content-secondary">{c.description}</span>
            {c.comparison && <span className="text-xs font-medium text-content-tertiary">{c.comparison}</span>}
          </Link>
        </li>
      ))}
    </ul>
  );
}
