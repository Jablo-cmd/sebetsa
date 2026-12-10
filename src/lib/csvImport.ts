import { parseCsv } from '@/lib/csv';

/**
 * Import-side helpers on top of the generic parser in csv.ts: strip the UTF-8
 * byte-order mark Excel adds, and drop rows that are entirely empty.
 */
export function parseCsvRecords(input: string): string[][] {
  const text = input.charCodeAt(0) === 0xfeff ? input.slice(1) : input;
  return parseCsv(text).filter((row) => row.some((cell) => cell.trim() !== ''));
}

/** True when the text ends inside an unclosed quote (a damaged or truncated file). */
export function hasUnclosedQuote(input: string): boolean {
  let inQuotes = false;
  for (let i = 0; i < input.length; i++) {
    if (input[i] === '"') {
      if (inQuotes && input[i + 1] === '"') i++;
      else inQuotes = !inQuotes;
    }
  }
  return inQuotes;
}
