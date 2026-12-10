import { useMemo, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import { Button } from '@/components/ui/Button';
import { PageContainer } from '@/components/ui/PageContainer';
import { PageHeader } from '@/components/ui/PageHeader';
import { ErrorAlert } from '@/components/ui/ErrorAlert';
import { NoActiveOrganizationNotice } from '@/components/ui/NoActiveOrganizationNotice';
import { useToast } from '@/components/ui/toast/useToast';
import { useCurrentOrganization } from '@/features/tenant/hooks/useCurrentOrganization';
import { useDepartments } from '@/features/employees/hooks/useDepartments';
import { usePositions } from '@/features/employees/hooks/usePositions';
import { employeeService } from '@/features/employees/services/employeeService';
import {
  MAX_IMPORT_BYTES,
  MAX_IMPORT_ROWS,
  employeeCsvTemplate,
  parseEmployeeCsv,
  type ImportParseResult,
} from '@/features/employees/utils/employeeImport';
import { getDbErrorMessage } from '@/lib/dbErrors';

type RowOutcome = { status: 'created' } | { status: 'failed'; message: string };

export function EmployeeImportPage() {
  const organization = useCurrentOrganization();
  const { departments } = useDepartments(organization?.id);
  const { positions } = usePositions(organization?.id);
  const { showToast } = useToast();
  const fileInput = useRef<HTMLInputElement>(null);

  const [fileName, setFileName] = useState<string | null>(null);
  const [fileText, setFileText] = useState<string | null>(null);
  const [readError, setReadError] = useState<string | null>(null);
  const [isImporting, setIsImporting] = useState(false);
  const [outcomes, setOutcomes] = useState<Record<number, RowOutcome>>({});

  const parsed: ImportParseResult | null = useMemo(
    () =>
      fileText === null
        ? null
        : parseEmployeeCsv(fileText, {
            departments: departments.map((d) => ({ id: d.id, name: d.name })),
            positions: positions.map((p) => ({ id: p.id, title: p.title, departmentId: p.departmentId })),
          }),
    [fileText, departments, positions],
  );

  const validRows = parsed?.rows.filter((r) => r.input !== null) ?? [];
  const invalidRows = parsed?.rows.filter((r) => r.input === null) ?? [];
  const finished = Object.keys(outcomes).length > 0 && !isImporting;
  const createdCount = Object.values(outcomes).filter((o) => o.status === 'created').length;
  const failedCount = Object.values(outcomes).filter((o) => o.status === 'failed').length;

  const handleFile = async (file: File | undefined) => {
    setOutcomes({});
    setReadError(null);
    if (!file) return;
    if (file.size > MAX_IMPORT_BYTES) {
      setFileName(file.name);
      setFileText(null);
      setReadError('The file is larger than 1 MB. Split it into smaller files.');
      return;
    }
    try {
      setFileName(file.name);
      setFileText(await file.text());
    } catch {
      setFileText(null);
      setReadError('That file could not be read.');
    }
  };

  const downloadTemplate = () => {
    const url = URL.createObjectURL(new Blob([employeeCsvTemplate()], { type: 'text/csv;charset=utf-8' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = 'employees-import-template.csv';
    a.click();
    URL.revokeObjectURL(url);
  };

  const handleImport = async () => {
    if (!organization || validRows.length === 0) return;
    setIsImporting(true);
    setOutcomes({});
    let created = 0;
    // One at a time: each row is a normal employee insert that passes the same
    // RLS and uniqueness rules as the Add employee form. Re-importing the same
    // file is safe, because existing employee numbers are rejected, not duplicated.
    for (const row of validRows) {
      try {
        await employeeService.createEmployee(organization.id, row.input!);
        created += 1;
        setOutcomes((prev) => ({ ...prev, [row.rowNumber]: { status: 'created' } }));
      } catch (err) {
        const code = (err as { code?: string }).code;
        const message =
          code === '23505'
            ? 'An employee with this employee number already exists.'
            : getDbErrorMessage(err, 'Could not create this employee.');
        setOutcomes((prev) => ({ ...prev, [row.rowNumber]: { status: 'failed', message } }));
      }
    }
    setIsImporting(false);
    showToast(`Imported ${created} of ${validRows.length} employees.`, { variant: created === validRows.length ? 'success' : 'error' });
  };

  if (!organization) {
    return (
      <PageContainer>
        <PageHeader title="Import employees" />
        <NoActiveOrganizationNotice resource="employees" />
      </PageContainer>
    );
  }

  return (
    <PageContainer>
      <PageHeader
        title="Import employees"
        description={`Add many employees at once from a CSV file (up to ${MAX_IMPORT_ROWS} per file).`}
        action={
          <Link
            to="/employees"
            className="focus-ring flex h-11 items-center rounded-lg px-3.5 text-sm font-medium text-content-secondary hover:bg-surface-sunken hover:text-content-primary"
          >
            Back to employees
          </Link>
        }
      />

      <div className="flex max-w-3xl flex-col gap-5">
        <section className="flex flex-col gap-2 rounded-card border border-border bg-surface-raised p-4 text-sm text-content-secondary">
          <p>
            Required columns: <strong>employee_number, first_name, last_name, start_date</strong> (written YYYY-MM-DD).
            Optional: email, phone, department, position, employment_type (full_time, part_time, contract, temporary).
          </p>
          <p>
            Departments and positions must already exist; they are matched by name and never created for you. Rows with
            problems are skipped and listed below; the rest can still be imported. Importing creates employee records only;
            it does not create logins or send any messages.
          </p>
          <div className="w-48">
            <Button type="button" variant="secondary" onClick={downloadTemplate}>
              Download template
            </Button>
          </div>
        </section>

        <section className="flex flex-col gap-2">
          <label htmlFor="employee-csv" className="text-sm font-medium text-content-primary">
            CSV file
          </label>
          <input
            id="employee-csv"
            ref={fileInput}
            type="file"
            accept=".csv,text/csv"
            disabled={isImporting}
            onChange={(e) => void handleFile(e.target.files?.[0])}
            className="text-sm text-content-primary file:mr-3 file:h-10 file:rounded-md file:border file:border-border-strong file:bg-surface-raised file:px-3 file:text-sm"
          />
          <ErrorAlert message={readError} />
        </section>

        {parsed && parsed.fileErrors.length > 0 && (
          <div className="rounded-card border border-danger-500/40 bg-danger-50 p-4 text-sm text-danger-600" role="alert">
            <p className="font-semibold">This file cannot be imported</p>
            <ul className="mt-1 list-disc pl-5">
              {parsed.fileErrors.map((m) => (
                <li key={m}>{m}</li>
              ))}
            </ul>
          </div>
        )}

        {parsed && parsed.fileErrors.length === 0 && (
          <>
            {parsed.unknownColumns.length > 0 && (
              <p className="text-sm text-content-secondary">
                Ignored columns: {parsed.unknownColumns.join(', ')}.
              </p>
            )}
            <p className="text-sm text-content-primary" aria-live="polite">
              <strong>{fileName}</strong>: {parsed.rows.length} rows, {validRows.length} ready to import, {invalidRows.length}{' '}
              with problems.
            </p>

            {invalidRows.length > 0 && (
              <div className="rounded-card border border-border bg-surface-raised p-4 text-sm">
                <p className="font-semibold text-content-primary">Rows that will be skipped</p>
                <ul className="mt-2 flex flex-col gap-1.5">
                  {invalidRows.map((r) => (
                    <li key={r.rowNumber} className="text-content-secondary">
                      <span className="font-medium text-content-primary">Row {r.rowNumber}:</span> {r.errors.join(' ')}
                    </li>
                  ))}
                </ul>
              </div>
            )}

            {validRows.length > 0 && (
              <div className="overflow-x-auto rounded-card border border-border">
                <table className="w-full text-left text-sm">
                  <caption className="sr-only">Employees that will be imported</caption>
                  <thead className="bg-surface-sunken text-content-secondary">
                    <tr>
                      <th scope="col" className="px-3 py-2">Row</th>
                      <th scope="col" className="px-3 py-2">Number</th>
                      <th scope="col" className="px-3 py-2">Name</th>
                      <th scope="col" className="px-3 py-2">Starts</th>
                      <th scope="col" className="px-3 py-2">Result</th>
                    </tr>
                  </thead>
                  <tbody>
                    {validRows.map((r) => {
                      const outcome = outcomes[r.rowNumber];
                      return (
                        <tr key={r.rowNumber} className="border-t border-border">
                          <td className="px-3 py-2">{r.rowNumber}</td>
                          <td className="px-3 py-2">{r.input!.employeeNumber}</td>
                          <td className="px-3 py-2">{r.input!.firstName} {r.input!.lastName}</td>
                          <td className="px-3 py-2">{r.input!.employmentStartDate}</td>
                          <td className="px-3 py-2">
                            {!outcome ? '' : outcome.status === 'created' ? 'Created' : <span className="text-danger-600">{outcome.message}</span>}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}

            {finished && (
              <p className="text-sm font-medium text-content-primary" role="status">
                Done: {createdCount} created, {failedCount} failed.
              </p>
            )}

            <div className="w-56">
              <Button
                type="button"
                onClick={() => void handleImport()}
                isLoading={isImporting}
                disabled={validRows.length === 0 || finished}
              >
                {`Import ${validRows.length} employee${validRows.length === 1 ? '' : 's'}`}
              </Button>
            </div>
          </>
        )}
      </div>
    </PageContainer>
  );
}
