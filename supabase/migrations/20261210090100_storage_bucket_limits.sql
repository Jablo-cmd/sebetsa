-- Enforce upload limits server-side. The web app already restricts uploads to
-- PDF/JPEG/PNG up to 10 MB, but that check lives in the browser; a direct call to
-- the Storage API could otherwise upload any type or size into these buckets.

update storage.buckets
   set file_size_limit = 10 * 1024 * 1024,
       allowed_mime_types = array['application/pdf', 'image/jpeg', 'image/png']
 where id in ('employee-documents', 'compliance-evidence', 'contract-documents');
