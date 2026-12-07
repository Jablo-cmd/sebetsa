import { cn } from '@/lib/cn';
import type { Organization } from '@/types/organization.types';

export interface OrganizationsTableProps {
  organizations: Organization[];
}

const STATUS_CLASSES: Record<Organization['status'], string> = {
  active: 'text-success-500',
  pending: 'text-warning-600 dark:text-warning-500',
  inactive: 'text-content-tertiary',
  suspended: 'text-danger-600',
};

export function OrganizationsTable({ organizations }: OrganizationsTableProps) {
  if (organizations.length === 0) {
    return (
      <p className="rounded-card border border-border bg-surface-raised px-4 py-10 text-center text-sm text-content-tertiary">
        No subscribers yet.
      </p>
    );
  }

  return (
    <div className="overflow-hidden rounded-card border border-border">
      <table className="w-full text-left text-sm">
        <thead>
          <tr className="border-b border-border bg-surface-raised text-xs uppercase tracking-wide text-content-tertiary">
            <th scope="col" className="px-4 py-3 font-medium">
              Subscriber
            </th>
            <th scope="col" className="px-4 py-3 font-medium">
              Industry
            </th>
            <th scope="col" className="px-4 py-3 font-medium">
              Status
            </th>
            <th scope="col" className="px-4 py-3 font-medium">
              Subscribed
            </th>
          </tr>
        </thead>
        <tbody>
          {organizations.map((organization) => {
            return (
              <tr key={organization.id} className="border-b border-border last:border-0">
                <td className="px-4 py-3 font-medium text-content-primary">{organization.name}</td>
                <td className="px-4 py-3 text-content-secondary">{organization.industry ?? '—'}</td>
                <td className={cn('px-4 py-3 capitalize', STATUS_CLASSES[organization.status])}>
                  {organization.status}
                </td>
                <td className="px-4 py-3 text-content-secondary">
                  {new Date(organization.createdAt).toLocaleDateString()}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
