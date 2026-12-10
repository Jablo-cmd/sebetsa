# POPIA working drafts — NOT LEGAL ADVICE, NOT APPROVED

Status: **DRAFT for review by a South African attorney / the Information Officer.**
Nothing in this file means Sebetsa "is POPIA compliant". It records what the
system actually does, so counsel can judge it, and lists the gaps found.
Responsible party for Sebetsa itself: Auris Nexus Technologies (Pty) Ltd.

## 1. Roles (to be confirmed legally)

- Each customer organisation (cleaning/facilities contractor) is likely the
  **responsible party** for its employees', clients' and site data.
- Auris Nexus is likely an **operator** processing on their behalf, and the
  responsible party for its own account/billing/contact data.
- Consequence: a written operator agreement (POPIA s20-21) is needed with
  every customer. **No such template exists yet.**

## 2. Personal information inventory (from the schema, not from policy)

| Area | Tables | Data | Sensitivity |
|---|---|---|---|
| Identity / login | profiles, auth users | name, email, phone, role, status | Personal |
| Workforce | employees, positions, departments, teams | employment details, status | Personal |
| HR documents | employee_documents (+ private storage) | contracts, IDs, certificates, **medical**, **disciplinary** | **Special personal information** (health; criminal/disciplinary behaviour) |
| Performance & training | performance_reviews, training_*, development_actions, employee_qualifications | reviews, training | Personal, HR-restricted |
| Attendance | attendance_records, breaks, corrections | clock times, site, shift | Personal; monitoring of employees |
| Leave | leave_requests, balances | leave dates, types (sick leave implies health data) | Personal / possibly special |
| Incidents | incidents, incident_affected_employees | injuries, affected staff | Possibly special (health) |
| Clients | clients, client_contacts, contracts, SLAs | client contact people, contract terms | Personal + juristic |
| Notifications | notifications, notification_preferences, notification_deliveries | email/phone destinations, message content, opt-in flags | Personal |
| Billing (platform) | subscription_* | organisation billing records | Business |
| Audit | audit_log | who did what, when (append-only) | Personal (actor identity) |

Not collected (verified by schema search): national ID number column, bank
details, GPS coordinates. Free-text fields and uploaded documents may still
contain them; the product does not prevent that.

## 3. Sub-processors in use or prepared (confirm contracts and transfer basis)

- Supabase (database, auth, storage) — project in eu-west-2 (London): **cross-border transfer** from South Africa (s72).
- Vercel — web hosting; request logs may include IP addresses.
- Resend (email) and Twilio (SMS/WhatsApp) — **prepared but not enabled**; no keys set.
- Error tracking — **none configured**; errors currently log to console only.

## 4. Gaps found (engineering facts)

1. **No retention or deletion policy implemented.** No scheduled purge, no
   erasure/anonymisation function. Deleting or anonymising a person's data on
   request (s24) cannot be done safely from the product today.
2. **No data-subject access export** (s23). An employee cannot download their data; staff would query the DB by hand.
3. **No consent record for notifications beyond the preference flags.** Opt-in is default-off (good), but there is no timestamped consent log or unsubscribe link in messages.
4. **No in-app privacy notice or terms acceptance** at first login.
5. **Security-compromise process** (s22) is not written. See section 6 for a starting point.
6. **Monitoring of employees** (attendance, audit) needs a documented lawful basis and notice to staff — a customer-side obligation the product should support with wording.
7. **Cross-border transfer** (London hosting) needs a documented basis.
8. Backups/restore not yet demonstrated (also a security-safeguard issue, s19).
9. Platform owner boundary: the platform administrator role is blocked by RLS
   from tenant operational data (tested, 44-check role matrix). Support access
   to tenant data would need an explicit, logged, customer-approved mechanism that does not exist.

## 5. Draft: privacy notice outline (to be written by counsel)

Who we are; what we collect and why (table above); lawful basis; who receives
it (sub-processors); cross-border transfer; retention periods *(to be decided)*;
rights (access, correction, deletion, objection, complaint to the Information
Regulator); how to contact the Information Officer *(to be appointed)*;
automated decisions *(none today)*.

## 6. Draft: security-compromise response outline

1. Detect and contain (revoke sessions/keys, disable affected role or tenant access).
2. Preserve evidence: `audit_log` is append-only; export Supabase auth/API logs.
3. Assess scope with the data inventory above.
4. Notify the Information Regulator and affected data subjects "as soon as reasonably possible" (s22); customers (responsible parties) first, per the operator agreement.
5. Record the incident, cause and remediation.
Contact details, owners and timelines: **to be filled in by the owner.**

## 7. Retention schedule — decisions needed from the owner/counsel

Proposed engineering default (not a legal position): keep operational data
while the contract is active; on termination, export to customer, then
anonymise/delete within a stated period; keep billing records for the
statutory period; keep audit log as long as the related records. Statutory
periods (e.g. employment and tax records) must be confirmed by counsel.

## 8. Engineering follow-ups this implies (not done)

- Subject-access export per employee (RPC + UI), restricted to HR/self.
- Anonymise-employee function with a reviewed migration and restore plan.
- Consent log + unsubscribe link in outbound messages.
- First-login notice/acceptance with versioned text.
