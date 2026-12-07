import { useAuth } from '@/features/auth/context/authContext';
import { useProfile } from '@/features/profile/context/profileContext';
import { rbacService } from '@/features/rbac/services/rbacService';
import {
  DashboardScreen,
  DashboardHeading,
} from '@/features/dashboard/components/DashboardPrimitives';
import { PlatformOverview } from '@/features/platform/components/PlatformOverview';
import { WorkspaceDashboard } from '@/features/dashboard/personas/WorkspaceDashboard';

/**
 * `/dashboard` is composed entirely from the signed-in role's own resolved
 * navigation (see WorkspaceDashboard) — no bespoke per-role dashboard with
 * hand-picked KPIs yet. Real, role-scoped widgets (staffing gaps, incidents,
 * SLA status) are a Phase 2 addition once those domains have data to show.
 */
export function DashboardPage() {
  const { user } = useAuth();
  const { profile } = useProfile();
  const isPlatformLevel = rbacService.can(user?.role ?? null, 'platform.view');

  if (isPlatformLevel) {
    return (
      <DashboardScreen>
        <DashboardHeading
          title={`Welcome back${profile?.firstName ? `, ${profile.firstName}` : ''}`}
          subtitle="Platform overview: subscribers and finances"
        />
        <PlatformOverview />
      </DashboardScreen>
    );
  }

  return <WorkspaceDashboard />;
}
