import { describe, expect, it } from 'vitest';
import { employeeCsvTemplate, parseEmployeeCsv, MAX_IMPORT_ROWS } from '@/features/employees/utils/employeeImport';

const lookups = {
  departments: [{ id: 'd1', name: 'Cleaning' }, { id: 'd2', name: 'Facilities' }],
  positions: [
    { id: 'p1', title: 'Cleaner', departmentId: 'd1' },
    { id: 'p2', title: 'Supervisor', departmentId: 'd1' },
    { id: 'p3', title: 'Supervisor', departmentId: 'd2' },
  ],
};
const H = 'employee_number,first_name,last_name,start_date,email,phone,department,position,employment_type';

describe('parseEmployeeCsv', () => {
  it('turns a valid row into a create input', () => {
    const r = parseEmployeeCsv(`${H}\nE1,Thandi,Mokoena,2026-01-15,t@x.test,+2711,Cleaning,Cleaner,Full Time`, lookups);
    expect(r.fileErrors).toEqual([]);
    expect(r.rows[0]!.errors).toEqual([]);
    expect(r.rows[0]!.input).toEqual({
      employeeNumber: 'E1', firstName: 'Thandi', lastName: 'Mokoena', email: 't@x.test', phone: '+2711',
      departmentId: 'd1', positionId: 'p1', employmentType: 'full_time', employmentStartDate: '2026-01-15',
    });
  });

  it('accepts alias headers in any case and order', () => {
    const r = parseEmployeeCsv('Surname,First Name,Staff Number,Start Date\nM,T,E9,2026-02-01', lookups);
    expect(r.fileErrors).toEqual([]);
    expect(r.rows[0]!.input?.employeeNumber).toBe('E9');
  });

  it('reports missing required columns for the whole file', () => {
    const r = parseEmployeeCsv('first_name,last_name\nA,B', lookups);
    expect(r.rows).toEqual([]);
    expect(r.fileErrors[0]).toContain('employee_number');
    expect(r.fileErrors[0]).toContain('start_date');
  });

  it('flags row errors with the spreadsheet row number and imports none of the bad rows', () => {
    const r = parseEmployeeCsv(`${H}\nE1,A,B,2026-13-40,bad,,,,\nE2,,B,2026-01-01,,,,,\nE3,C,D,2026-01-01,,,,,`, lookups);
    expect(r.rows[0]!.rowNumber).toBe(2);
    expect(r.rows[0]!.errors.join(' ')).toContain('real date');
    expect(r.rows[0]!.errors.join(' ')).toContain('Email');
    expect(r.rows[1]!.errors).toEqual(['First name is required.']);
    expect(r.rows[2]!.input).not.toBeNull();
  });

  it('rejects non-ISO dates such as 15/01/2026 instead of guessing day/month order', () => {
    const r = parseEmployeeCsv(`${H}\nE1,A,B,15/01/2026,,,,,`, lookups);
    expect(r.rows[0]!.errors[0]).toContain('YYYY-MM-DD');
  });

  it('catches duplicate employee numbers inside the file, case-insensitively', () => {
    const r = parseEmployeeCsv(`${H}\nE1,A,B,2026-01-01,,,,,\ne1,C,D,2026-01-01,,,,,`, lookups);
    expect(r.rows[1]!.errors).toEqual(['Employee number repeats row 2.']);
  });

  it('rejects unknown departments, positions and types rather than creating them', () => {
    const r = parseEmployeeCsv(`${H}\nE1,A,B,2026-01-01,,,Nope,,\nE2,A,B,2026-01-01,,,,Ghost,\nE3,A,B,2026-01-01,,,,,casual`, lookups);
    expect(r.rows[0]!.errors[0]).toContain('Department "Nope"');
    expect(r.rows[1]!.errors[0]).toContain('Position "Ghost"');
    expect(r.rows[2]!.errors[0]).toContain('Employment type');
  });

  it('disambiguates a position title using the department', () => {
    const ambiguous = parseEmployeeCsv(`${H}\nE1,A,B,2026-01-01,,,,Supervisor,`, lookups);
    expect(ambiguous.rows[0]!.errors[0]).toContain('more than one');
    const ok = parseEmployeeCsv(`${H}\nE1,A,B,2026-01-01,,,Facilities,Supervisor,`, lookups);
    expect(ok.rows[0]!.input?.positionId).toBe('p3');
  });

  it('refuses oversized, empty, header-only and damaged files', () => {
    expect(parseEmployeeCsv('', lookups).fileErrors[0]).toContain('empty');
    expect(parseEmployeeCsv(H, lookups).fileErrors.join(' ')).toContain('no employees');
    expect(parseEmployeeCsv(`${H}\nE1,"A,B`, lookups).fileErrors[0]).toContain('damaged');
    const many = `${H}\n` + Array.from({ length: MAX_IMPORT_ROWS + 1 }, (_, i) => `E${i},A,B,2026-01-01,,,,,`).join('\n');
    expect(parseEmployeeCsv(many, lookups).fileErrors.join(' ')).toContain(String(MAX_IMPORT_ROWS));
  });

  it('lists columns it does not recognise', () => {
    const r = parseEmployeeCsv('employee_number,first_name,last_name,start_date,shoe_size\nE1,A,B,2026-01-01,9', lookups);
    expect(r.unknownColumns).toEqual(['shoe_size']);
    expect(r.rows[0]!.input).not.toBeNull();
  });
});

describe('employeeCsvTemplate', () => {
  it('round-trips through the parser', () => {
    const r = parseEmployeeCsv(employeeCsvTemplate(), lookups);
    expect(r.fileErrors).toEqual([]);
    expect(r.rows[0]!.errors).toEqual([]);
  });
});
