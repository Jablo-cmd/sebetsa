import { describe, expect, it } from 'vitest';
import { hasUnclosedQuote, parseCsvRecords } from '@/lib/csvImport';

describe('parseCsvRecords', () => {
  it('strips a UTF-8 BOM and drops blank rows', () => {
    expect(parseCsvRecords('﻿a,b\n\n,\n1,2\n')).toEqual([['a', 'b'], ['1', '2']]);
  });
  it('keeps quoted commas and newlines', () => {
    expect(parseCsvRecords('n,t\n"Smith, Jo","x\ny"')).toEqual([['n', 't'], ['Smith, Jo', 'x\ny']]);
  });
  it('returns nothing for empty input', () => {
    expect(parseCsvRecords('')).toEqual([]);
  });
});

describe('hasUnclosedQuote', () => {
  it('detects truncated quoted fields', () => {
    expect(hasUnclosedQuote('a,"b')).toBe(true);
    expect(hasUnclosedQuote('a,"b ""c"" d"')).toBe(false);
  });
});
