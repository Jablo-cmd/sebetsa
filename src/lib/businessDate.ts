/**
 * Business dates.
 *
 * A "business date" (`YYYY-MM-DD`) is the calendar day in the organisation's
 * timezone, not in UTC and not in whatever timezone the visitor's browser is
 * set to. `new Date().toISOString().slice(0, 10)` is UTC, so for a South
 * African organisation (UTC+2) it returns *yesterday* between 00:00 and 02:00.
 * Month boundaries built with `new Date(y, m, 1).toISOString()` are worse: local
 * midnight is the previous day in UTC, so "1 December" becomes "30 November".
 *
 * Everything here is independent of the machine's timezone.
 */

/** Default for South African tenants; matches `organizations.timezone`. */
export const DEFAULT_TIME_ZONE = 'Africa/Johannesburg';

/** The calendar date of `instant` in `timeZone`, as `YYYY-MM-DD`. */
export function dateInTimeZone(instant: Date, timeZone: string = DEFAULT_TIME_ZONE): string {
  // The en-CA locale formats dates as YYYY-MM-DD.
  return instant.toLocaleDateString('en-CA', { timeZone });
}

/** Today's business date in `timeZone`. `now` is injectable for tests. */
export function todayInTimeZone(timeZone: string = DEFAULT_TIME_ZONE, now: Date = new Date()): string {
  return dateInTimeZone(now, timeZone);
}

/** A `Date` built from local calendar components (e.g. a date-picker value) as `YYYY-MM-DD`. */
export function localDateString(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

function parseIsoDate(iso: string): { y: number; m: number; d: number } {
  const [y, m, d] = iso.split('-').map(Number);
  return { y: y ?? 0, m: m ?? 1, d: d ?? 1 };
}

function formatUtc(ms: number): string {
  return new Date(ms).toISOString().slice(0, 10);
}

/** Adds calendar days to a `YYYY-MM-DD` string. Pure calendar arithmetic, no timezone involved. */
export function addDaysToIsoDate(iso: string, days: number): string {
  const { y, m, d } = parseIsoDate(iso);
  return formatUtc(Date.UTC(y, m - 1, d + days));
}

/** First and last day (inclusive) of the month containing the business date `iso`. */
export function monthRangeOf(iso: string): { start: string; end: string } {
  const { y, m } = parseIsoDate(iso);
  return { start: formatUtc(Date.UTC(y, m - 1, 1)), end: formatUtc(Date.UTC(y, m, 0)) };
}

/** First and last day (inclusive) of the current month in `timeZone`. */
export function currentMonthRange(
  timeZone: string = DEFAULT_TIME_ZONE,
  now: Date = new Date(),
): { start: string; end: string } {
  return monthRangeOf(todayInTimeZone(timeZone, now));
}

/** The calendar year of the current business date in `timeZone`. */
export function currentYear(timeZone: string = DEFAULT_TIME_ZONE, now: Date = new Date()): number {
  return parseIsoDate(todayInTimeZone(timeZone, now)).y;
}
