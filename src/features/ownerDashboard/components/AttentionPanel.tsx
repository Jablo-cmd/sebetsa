import { Link } from 'react-router-dom';
import type { AttentionItem } from '@/features/ownerDashboard/utils/cards';

export function AttentionPanel({ items }: { items: AttentionItem[] | null }) {
  return (
    <section aria-labelledby="needs-attention" className="rounded-card border border-border bg-surface-raised p-5">
      <h2 id="needs-attention" className="text-sm font-semibold tracking-tight text-content-primary">What needs your attention</h2>
      {items === null ? (
        <div className="mt-3 h-16 animate-pulse rounded bg-surface-sunken" aria-hidden="true" />
      ) : items.length === 0 ? (
        <p className="mt-3 text-sm text-content-secondary">Nothing needs attention right now. Overdue work, expiries, incidents and attendance gaps will appear here as they arise.</p>
      ) : (
        <ul className="mt-3 divide-y divide-border">
          {items.map((i) => (
            <li key={i.key}>
              <Link to={i.to} className="focus-ring flex items-center justify-between gap-3 rounded py-2.5 text-sm hover:bg-surface-sunken">
                <span className="flex items-center gap-2 text-content-primary">
                  <span className={`h-2 w-2 shrink-0 rounded-full ${i.severity === 'danger' ? 'bg-danger-500' : 'bg-warning-500'}`} aria-hidden="true" />
                  {i.label}
                  <span className="sr-only">{i.severity === 'danger' ? ' (urgent)' : ' (needs review)'}</span>
                </span>
                <span className={`font-semibold ${i.severity === 'danger' ? 'text-danger-600' : 'text-warning-600'}`}>{i.count}</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
