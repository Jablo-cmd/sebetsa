import { toCsv } from '@/lib/csv';
import { hasUnclosedQuote, parseCsvRecords } from '@/lib/csvImport';
import type { CreateEmployeeInput, EmploymentType } from '@/features/employees/types/employee.types';

export const MAX_IMPORT_ROWS = 500;
export const MAX_IMPORT_BYTES = 1_000_000;

export const EMPLOYEE_CSV_TEMPLATE_HEADERS = [
  'employee_number',
  'first_name',
  'last_name',
  'start_date',
  'email',
  'phone',
  'department',
  'position',
  'employment_type',
] as const;

type Column = (typeof EMPLOYEE_CSV_TEMPLATE_HEADERS)[number];

/** Accepted header spellings (case/space/underscore-insensitive) mapped to the canonical column. */
const HEADER_ALIASES: Record<string, Column> = {
  employeenumber: 'employee_number',
  employeeno: 'employee_number',
  employeeid: 'employee_number',
  staffnumber: 'employee_number',
  firstname: 'first_name',
  name: 'first_name',
  lastname: 'last_name',
  surname: 'last_name',
  startdate: 'start_date',
  employmentstartdate: 'start_date',
  datestarted: 'start_date',
  email: 'email',
  emailaddress: 'email',
  phone: 'phone',
  cell: 'phone',
  mobile: 'phone',
  phonenumber: 'phone',
  department: 'department',
  position: 'position',
  jobtitle: 'position',
  employmenttype: 'employment_type',
  type: 'employment_type',
};

const REQUIRED: readonly Column[] = ['employee_number', 'first_name', 'last_name', 'start_date'];

const EMPLOYMENT_TYPES: Record<string, EmploymentType> = {
  fulltime: 'full_time',
  parttime: 'part_time',
  contract: 'contract',
  temporary: 'temporary',
  temp: 'temporary',
};

const EMAIL_PATTERN = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
const ISO_DATE = /^(\d{4})-(\d{2})-(\d{2})$/;

const canonical = (value: string) => value.toLowerCase().replace(/[^a-z0-9]/g, '');

function isRealIsoDate(value: string): boolean {
  const m = ISO_DATE.exec(value);
  if (!m) return false;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const date = new Date(Date.UTC(y, mo - 1, d));
  return date.getUTCFullYear() === y && date.getUTCMonth() === mo - 1 && date.getUTCDate() === d;
}

export interface ImportRow {
  /** 1-based row number in the file, counting the header as row 1 (what the user sees in a spreadsheet). */
  rowNumber: number;
  input: CreateEmployeeInput | null;
  errors: string[];
}

export interface ImportParseResult {
  /** File-level problems; when non-empty no rows are produced. */
  fileErrors: string[];
  rows: ImportRow[];
  unknownColumns: string[];
}

export interface ImportLookups {
  departments: { id: string; name: string }[];
  positions: { id: string; title: string; departmentId: string | null }[];
}

export function parseEmployeeCsv(text: string, lookups: ImportLookups): ImportParseResult {
  const empty = (fileErrors: string[]): ImportParseResult => ({ fileErrors, rows: [], unknownColumns: [] });

  if (text.length > MAX_IMPORT_BYTES) return empty(['The file is larger than 1 MB. Split it into smaller files.']);
  if (hasUnclosedQuote(text)) return empty(['The file looks damaged: a quoted value is never closed.']);

  const table = parseCsvRecords(text);
  if (table.length === 0) return empty(['The file is empty.']);

  const headerCells = table[0] ?? [];
  const header = headerCells.map((cell) => HEADER_ALIASES[canonical(cell)] ?? null);
  const unknownColumns = headerCells.filter((cell, i) => header[i] === null && cell.trim() !== '');
  const seen = new Set<Column>();
  const duplicateColumns: string[] = [];
  for (const col of header) {
    if (!col) continue;
    if (seen.has(col)) duplicateColumns.push(col);
    seen.add(col);
  }
  const missing = REQUIRED.filter((c) => !seen.has(c));
  const fileErrors: string[] = [];
  if (missing.length) fileErrors.push(`Missing required column(s): ${missing.join(', ')}.`);
  if (duplicateColumns.length) fileErrors.push(`Column(s) appear more than once: ${[...new Set(duplicateColumns)].join(', ')}.`);
  if (table.length === 1) fileErrors.push('The file has a header row but no employees.');
  if (table.length - 1 > MAX_IMPORT_ROWS) fileErrors.push(`The file has more than ${MAX_IMPORT_ROWS} employees. Split it into smaller files.`);
  if (fileErrors.length) return { fileErrors, rows: [], unknownColumns };

  const deptByName = new Map(lookups.departments.map((d) => [d.name.trim().toLowerCase(), d.id]));
  const numbersSeen = new Map<string, number>();
  const rows: ImportRow[] = [];

  table.slice(1).forEach((cells, index) => {
    const rowNumber = index + 2;
    const get = (col: Column): string => {
      const at = header.indexOf(col);
      return at === -1 ? '' : (cells[at] ?? '').trim();
    };
    const errors: string[] = [];

    const employeeNumber = get('employee_number');
    const firstName = get('first_name');
    const lastName = get('last_name');
    const startDate = get('start_date');
    const email = get('email');
    const phone = get('phone');
    const departmentName = get('department');
    const positionTitle = get('position');
    const typeRaw = get('employment_type');

    if (!employeeNumber) errors.push('Employee number is required.');
    if (!firstName) errors.push('First name is required.');
    if (!lastName) errors.push('Last name is required.');
    if (!startDate) errors.push('Start date is required.');
    else if (!isRealIsoDate(startDate)) errors.push('Start date must be a real date written YYYY-MM-DD.');
    if (email && !EMAIL_PATTERN.test(email)) errors.push('Email address is not valid.');

    let departmentId: string | null = null;
    if (departmentName) {
      departmentId = deptByName.get(departmentName.toLowerCase()) ?? null;
      if (!departmentId) errors.push(`Department "${departmentName}" does not exist. Create it first or leave the cell empty.`);
    }

    let positionId: string | null = null;
    if (positionTitle) {
      const matches = lookups.positions.filter(
        (p) => p.title.trim().toLowerCase() === positionTitle.toLowerCase() && (!departmentId || p.departmentId === departmentId || p.departmentId === null),
      );
      const only = matches[0];
      if (matches.length === 1 && only) positionId = only.id;
      else if (matches.length === 0) errors.push(`Position "${positionTitle}" does not exist. Create it first or leave the cell empty.`);
      else errors.push(`Position "${positionTitle}" matches more than one position; add the department to disambiguate.`);
    }

    let employmentType: EmploymentType | undefined;
    if (typeRaw) {
      employmentType = EMPLOYMENT_TYPES[canonical(typeRaw)];
      if (!employmentType) errors.push(`Employment type "${typeRaw}" is not one of full_time, part_time, contract, temporary.`);
    }

    if (employeeNumber) {
      const key = employeeNumber.toLowerCase();
      const first = numbersSeen.get(key);
      if (first !== undefined) errors.push(`Employee number repeats row ${first}.`);
      else numbersSeen.set(key, rowNumber);
    }

    rows.push({
      rowNumber,
      errors,
      input: errors.length
        ? null
        : {
            employeeNumber,
            firstName,
            lastName,
            email: email || null,
            phone: phone || null,
            departmentId,
            positionId,
            employmentType,
            employmentStartDate: startDate,
          },
    });
  });

  return { fileErrors: [], rows, unknownColumns };
}

/** A blank template the user can fill in; includes one example row. */
export function employeeCsvTemplate(): string {
  const example: Record<Column, string> = {
    employee_number: 'E-1001',
    first_name: 'Thandi',
    last_name: 'Mokoena',
    start_date: '2026-01-15',
    email: 'thandi@example.com',
    phone: '+27110000000',
    department: '',
    position: '',
    employment_type: 'full_time',
  };
  return toCsv([example], EMPLOYEE_CSV_TEMPLATE_HEADERS.map((key) => ({ key, header: key }))) + '\r\n';
}
