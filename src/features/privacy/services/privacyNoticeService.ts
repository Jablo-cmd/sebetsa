import { supabase } from '@/lib/supabase';

/** True when the signed-in user has acknowledged this notice version. */
async function hasAccepted(version: string): Promise<boolean> {
  const { data, error } = await supabase
    .from('privacy_notice_acceptances')
    .select('id')
    .eq('notice_version', version)
    .limit(1);
  if (error) throw error;
  return (data ?? []).length > 0;
}

/** Records the acknowledgement for the signed-in user (the database fixes who and when). */
async function accept(version: string): Promise<void> {
  const { error } = await supabase.rpc('accept_privacy_notice', { p_version: version });
  if (error) throw error;
}

export const privacyNoticeService = { hasAccepted, accept };
