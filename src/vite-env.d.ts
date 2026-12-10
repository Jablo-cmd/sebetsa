/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_SUPABASE_URL: string;
  readonly VITE_SUPABASE_ANON_KEY: string;
  readonly VITE_APP_NAME?: string;
  /** 'true' forces privileged roles without MFA onto the enrolment page. Off by default. */
  readonly VITE_ENFORCE_MFA?: string;
  readonly VITE_REQUIRE_PRIVACY_ACK?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
