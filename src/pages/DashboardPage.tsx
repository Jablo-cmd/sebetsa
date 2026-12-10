import { Navigate } from 'react-router-dom';
import { useAuth } from '@/features/auth/context/authContext';
import { useProfile } from '@/features/profile/context/profileContext';
import { rbacService } from '@/features/rbac/services/rbacService';
import {
  DashboardScreen,
  DashboardHeading,
} from '@/features/dashboard/components/DashboardPrimitives';
import { CommandCenter } from '@/features/platform/components/CommandCenter';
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

  if (user?.role === 'client_user') {
    return <Navigate to="/portal" replace />;
  }

  if (isPlatformLevel) {
    return (
      <DashboardScreen>
        <DashboardHeading
          title={`Welcome back${profile?.firstName ? `, ${profile.firstName}` : ''}`}
          subtitle="Platform command center"
        />
        <CommandCenter />
      </DashboardScreen>
    );
  }

  return <WorkspaceDashboard />;
}
