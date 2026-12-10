import { useProfile } from '@/features/profile/context/profileContext';
import { useTenant } from '@/features/tenant/context/tenantContext';
import { useAuth } from '@/features/auth/context/authContext';
import { hasPermission } from '@/features/rbac';
import { resolveNavForRole } from '@/features/rbac/constants/navigation';
import {
  DashboardHeading,
  DashboardScreen,
  InfoPanel,
  QuickActionsPanel,
  type QuickAction,
} from '@/features/dashboard/components/DashboardPrimitives';
import { SetupChecklist } from '@/features/onboarding/components/SetupChecklist';
import { OwnerDashboard } from '@/features/ownerDashboard/components/OwnerDashboard';

/**
 * Built entirely from the role's own resolved navigation — so it can only
 * ever surface functions the role genuinely has (e.g. an employee gets
 * Scheduling + Attendance + Tasks; a site_manager additionally gets
 * Workforce). No placeholders, no advertising of anything unbuilt.
 *
 * A role holding reports.view additionally gets the operational-exceptions
 * row at the top — real overdue/pending/expiring counts, not a static
 * welcome sentence. An employee (who lacks reports.view, matching the same
 * permission that gates /reports) keeps the simpler "what's in my
 * workspace today" view, which is already the right shape for that role.
 */
export function WorkspaceDashboard() {
  const { user } = useAuth();
  const { profile } = useProfile();
  const { tenant } = useTenant();

  const nav = resolveNavForRole(user?.role ?? null);
  const items = nav.flatMap((g) => g.items);
  const workspaceItems = items.filter((i) => i.path !== '/dashboard' && i.path !== '/my-profile');
  const substantiveItems = workspaceItems.filter(
    (i) => !['/messages', '/announcements', '/notifications/settings'].includes(i.path),
  );

  const quickActions: QuickAction[] = workspaceItems
    .slice(0, 6)
    .map((i) => ({ label: i.label, description: '', to: i.path, icon: i.icon }));

  const showSetup = user?.role === 'organization_administrator' && Boolean(tenant?.organization?.id) && Boolean(user?.id);
  const showExceptions = hasPermission(user?.role ?? null, 'reports.view') && tenant?.organization?.id;

  return (
    <DashboardScreen>
      <DashboardHeading
        title={`Welcome${profile?.firstName ? `, ${profile.firstName}` : ''}`}
        subtitle={`${profile?.role ? profile.role.replace(/_/g, ' ') : 'Team member'}${
          tenant?.organization.name ? ` at ${tenant.organization.name}` : ''
        }`}
      />

      {showSetup && tenant?.organization && user && <SetupChecklist tenantId={tenant.organization.id} profileId={user.id} />}

      {showExceptions && tenant?.organization && (
        <OwnerDashboard
          orgWide={user?.role === 'organization_administrator' || user?.role === 'operations_manager'}
          canSeeSubscription={user?.role === 'organization_administrator'}
        />
      )}

      {!showExceptions && (
        <InfoPanel title="Your Workspace">
          <p className="text-sm text-content-secondary">
            {substantiveItems.length > 0
              ? `Your workspace covers ${substantiveItems.map((i) => i.label).join(', ')}, plus messages and announcements.`
              : 'Your workspace currently covers messages, announcements and your profile.'}
          </p>
        </InfoPanel>
      )}

      <QuickActionsPanel actions={quickActions} />
    </DashboardScreen>
  );
}
