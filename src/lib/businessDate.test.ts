import { describe, expect, it } from 'vitest';
import {
  addDaysToIsoDate,
  currentMonthRange,
  currentYear,
  dateInTimeZone,
  localDateString,
  monthRangeOf,
  todayInTimeZone,
} from './businessDate';

// SAST is UTC+2 all year (no DST).
describe('todayInTimeZone (Africa/Johannesburg)', () => {
  it('is still the same day at 23:30 local', () => {
    expect(todayInTimeZone('Africa/Johannesburg', new Date('2026-12-10T21:30:00Z'))).toBe('2026-12-10');
  });
  it('rolls over at local midnight, not UTC midnight', () => {
    expect(todayInTimeZone('Africa/Johannesburg', new Date('2026-12-10T21:59:59Z'))).toBe('2026-12-10');
    expect(todayInTimeZone('Africa/Johannesburg', new Date('2026-12-10T22:00:00Z'))).toBe('2026-12-11');
  });
  it('is the next day at 00:30 local (UTC date would still be yesterday)', () => {
    const instant = new Date('2026-12-10T22:30:00Z');
    expect(instant.toISOString().slice(0, 10)).toBe('2026-12-10');
    expect(todayInTimeZone('Africa/Johannesburg', instant)).toBe('2026-12-11');
  });
  it('handles the year boundary', () => {
    expect(todayInTimeZone('Africa/Johannesburg', new Date('2026-12-31T22:30:00Z'))).toBe('2027-01-01');
  });
});

describe('daylight saving zones', () => {
  it('uses the offset in force on that date (Europe/London, GMT in winter, BST in summer)', () => {
    expect(dateInTimeZone(new Date('2026-01-15T23:30:00Z'), 'Europe/London')).toBe('2026-01-15');
    expect(dateInTimeZone(new Date('2026-07-15T23:30:00Z'), 'Europe/London')).toBe('2026-07-16');
  });
  it('handles the spring-forward day (America/New_York, 2026-03-08)', () => {
    expect(dateInTimeZone(new Date('2026-03-08T04:59:00Z'), 'America/New_York')).toBe('2026-03-07');
    expect(dateInTimeZone(new Date('2026-03-08T05:00:00Z'), 'America/New_York')).toBe('2026-03-08');
    expect(dateInTimeZone(new Date('2026-03-09T03:59:00Z'), 'America/New_York')).toBe('2026-03-08');
  });
  it('handles the fall-back day (America/New_York, 2026-11-01)', () => {
    expect(dateInTimeZone(new Date('2026-11-01T03:59:00Z'), 'America/New_York')).toBe('2026-10-31');
    expect(dateInTimeZone(new Date('2026-11-02T04:59:00Z'), 'America/New_York')).toBe('2026-11-01');
    expect(dateInTimeZone(new Date('2026-11-02T05:00:00Z'), 'America/New_York')).toBe('2026-11-02');
  });
});

describe('month and day arithmetic', () => {
  it('month range is the first and last day, inclusive', () => {
    expect(monthRangeOf('2026-12-10')).toEqual({ start: '2026-12-01', end: '2026-12-31' });
    expect(monthRangeOf('2026-02-15')).toEqual({ start: '2026-02-01', end: '2026-02-28' });
    expect(monthRangeOf('2028-02-15')).toEqual({ start: '2028-02-01', end: '2028-02-29' });
  });
  it('the current month follows the business date, not UTC', () => {
    // 00:30 on 1 January in SAST is still 31 December in UTC.
    const instant = new Date('2026-12-31T22:30:00Z');
    expect(currentMonthRange('Africa/Johannesburg', instant)).toEqual({ start: '2027-01-01', end: '2027-01-31' });
    expect(currentYear('Africa/Johannesburg', instant)).toBe(2027);
  });
  it('adds calendar days across month and year ends', () => {
    expect(addDaysToIsoDate('2026-12-10', 30)).toBe('2027-01-09');
    expect(addDaysToIsoDate('2026-03-01', -1)).toBe('2026-02-28');
  });
  it('localDateString keeps the local calendar day (not the UTC one)', () => {
    expect(localDateString(new Date(2026, 11, 1))).toBe('2026-12-01');
  });
});
