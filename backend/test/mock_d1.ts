import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { DatabaseSync, type SQLInputValue } from 'node:sqlite';
import { fileURLToPath } from 'node:url';

function normalizeBindParam(value: unknown): SQLInputValue {
  if (value === undefined) return null;
  if (value instanceof Uint8Array) return value;
  if (value instanceof ArrayBuffer) return new Uint8Array(value);
  return value as SQLInputValue;
}

class MockD1PreparedStatement {
  constructor(
    private readonly db: DatabaseSync,
    private readonly sql: string,
    private readonly params: SQLInputValue[] = [],
  ) {}

  bind(...values: unknown[]): D1PreparedStatement {
    return new MockD1PreparedStatement(
      this.db,
      this.sql,
      values.map(normalizeBindParam),
    ) as unknown as D1PreparedStatement;
  }

  async first<T = Record<string, unknown>>(colName?: string): Promise<T | null> {
    const stmt = this.db.prepare(this.sql);
    const row = stmt.get(...this.params) as Record<string, unknown> | undefined;
    if (!row) return null;
    if (colName !== undefined) {
      return (row[colName] as T | undefined) ?? null;
    }
    return { ...row } as T;
  }

  async all<T = Record<string, unknown>>(): Promise<D1Result<T>> {
    const stmt = this.db.prepare(this.sql);
    const rows = stmt.all(...this.params) as Array<Record<string, unknown>>;
    return {
      results: rows.map((r) => ({ ...r }) as T),
      success: true,
      meta: {
        duration: 0,
        size_after: 0,
        rows_read: rows.length,
        rows_written: 0,
        last_row_id: 0,
        changed_db: false,
        changes: 0,
      },
    };
  }

  async run(): Promise<D1Response> {
    const stmt = this.db.prepare(this.sql);
    const res = stmt.run(...this.params);
    return {
      success: true,
      meta: {
        duration: 0,
        size_after: 0,
        rows_read: 0,
        rows_written: Number(res.changes),
        last_row_id: Number(res.lastInsertRowid),
        changed_db: Number(res.changes) > 0,
        changes: Number(res.changes),
      },
    };
  }

  async raw<T = unknown[]>(): Promise<T[]> {
    const all = await this.all();
    return all.results.map((r) => Object.values(r as Record<string, unknown>)) as T[];
  }
}

export class MockD1Database {
  readonly sqlite: DatabaseSync;

  constructor() {
    this.sqlite = new DatabaseSync(':memory:');
    this.sqlite.exec('PRAGMA foreign_keys = ON;');
    const here = dirname(fileURLToPath(import.meta.url));
    const migrationSql = readFileSync(
      resolve(here, '../migrations/0001_init.sql'),
      'utf8',
    );
    const otpMigrationSql = readFileSync(
      resolve(here, '../migrations/0002_otp.sql'),
      'utf8',
    );
    this.sqlite.exec(migrationSql);
    this.sqlite.exec(otpMigrationSql);
  }

  prepare(query: string): D1PreparedStatement {
    return new MockD1PreparedStatement(this.sqlite, query) as unknown as D1PreparedStatement;
  }

  async batch<T = unknown>(statements: D1PreparedStatement[]): Promise<D1Result<T>[]> {
    const results: D1Result<T>[] = [];
    this.sqlite.exec('BEGIN IMMEDIATE;');
    try {
      for (const stmt of statements) {
        const res = await stmt.run();
        results.push({
          results: [],
          success: true,
          meta: res.meta,
        });
      }
      this.sqlite.exec('COMMIT;');
      return results;
    } catch (err) {
      this.sqlite.exec('ROLLBACK;');
      throw err;
    }
  }

  async exec(query: string): Promise<D1ExecResult> {
    this.sqlite.exec(query);
    return { count: 1, duration: 0 };
  }

  async dump(): Promise<ArrayBuffer> {
    return new ArrayBuffer(0);
  }
}
