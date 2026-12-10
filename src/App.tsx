import type { ReactNode } from 'react';
import { BrowserRouter, useLocation } from 'react-router-dom';
import { ErrorBoundary } from '@/components/ErrorBoundary';
import { ToastProvider } from '@/components/ui/toast/ToastProvider';
import { AuthProvider } from '@/features/auth/context/AuthProvider';
import { ProfileProvider } from '@/features/profile/context/ProfileProvider';
import { TenantProvider } from '@/features/tenant/context/TenantProvider';
import { AppRoutes } from '@/app/AppRoutes';

// Vite's import.meta.env.BASE_URL, minus the trailing slash React Router doesn't want.
const routerBasename = import.meta.env.BASE_URL.replace(/\/$/, '') || '/';

/** Clears a caught error when the user navigates elsewhere, so one broken screen doesn't trap the whole app. */
function RouteErrorBoundary({ children }: { children: ReactNode }) {
  const location = useLocation();
  return <ErrorBoundary resetKey={location.pathname}>{children}</ErrorBoundary>;
}

export function App() {
  return (
    <BrowserRouter basename={routerBasename} future={{ v7_startTransition: true, v7_relativeSplatPath: true }}>
      <ToastProvider>
        <AuthProvider>
          <ProfileProvider>
            <TenantProvider>
              <RouteErrorBoundary>
                <AppRoutes />
              </RouteErrorBoundary>
            </TenantProvider>
          </ProfileProvider>
        </AuthProvider>
      </ToastProvider>
    </BrowserRouter>
  );
}
