import { useState } from 'react';
import { Outlet } from 'react-router-dom';
import { DashboardHeader } from '@/components/layout/DashboardHeader';
import { DashboardSidebar } from '@/components/layout/DashboardSidebar';
import { AppFooter } from '@/components/layout/AppFooter';
import { CloseIcon } from '@/components/ui/icons';
import { usePresenceHeartbeat } from '@/features/platform/hooks/usePresenceHeartbeat';
import { usePermissions } from '@/hooks/usePermissions';
import { MfaRequiredBanner } from '@/features/mfa/components/MfaRequiredBanner';

export function DashboardLayout() {
  const [isMobileNavOpen, setIsMobileNavOpen] = useState(false);
  const { can } = usePermissions();
  usePresenceHeartbeat(!can('platform.view'));

  return (
    <div className="flex h-dvh flex-col overflow-hidden bg-surface-sunken">
      <DashboardHeader onMenuClick={() => setIsMobileNavOpen(true)} />

      <div className="flex flex-1 overflow-hidden">
        <aside className="hidden w-72 shrink-0 p-3 pr-0 md:block">
          <div className="h-full overflow-hidden rounded-2xl border border-sidebar-border bg-sidebar shadow-card dark:shadow-card-dark">
            <DashboardSidebar />
          </div>
        </aside>

        {isMobileNavOpen && (
          <div className="fixed inset-0 z-30 md:hidden">
            <div
              className="absolute inset-0 bg-black/40"
              onClick={() => setIsMobileNavOpen(false)}
              aria-hidden="true"
            />
            <div className="absolute inset-y-0 left-0 flex w-72 max-w-[80vw] flex-col border-r border-sidebar-border bg-sidebar shadow-card dark:shadow-card-dark">
              <div className="flex h-16 shrink-0 items-center justify-between border-b border-sidebar-border px-4">
                <span className="text-sm font-semibold uppercase tracking-wide text-sidebar-fg/90">
                  Menu
                </span>
                <button
                  type="button"
                  onClick={() => setIsMobileNavOpen(false)}
                  aria-label="Close menu"
                  className="focus-ring rounded-md p-1.5 text-sidebar-fg/70 hover:text-sidebar-fg"
                >
                  <CloseIcon className="h-5 w-5" />
                </button>
              </div>
              <DashboardSidebar onNavigate={() => setIsMobileNavOpen(false)} />
            </div>
          </div>
        )}

        <main className="flex min-w-0 flex-1 flex-col overflow-y-auto overflow-x-hidden overscroll-x-none">
          <MfaRequiredBanner />
          <Outlet />
        </main>
      </div>

      <AppFooter />
    </div>
  );
}
