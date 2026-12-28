# sqlcorruption-review — Scripts

## capture-corruption-evidence.sql

Read-only T-SQL that collects the evidence `/sqlcorruption-review` reads, except
the consistency check itself. It does not run `DBCC CHECKDB`, and it changes,
repairs and restores nothing. Its only write is to its own temp table.

| Section | Returns | Feeds |
|---------|---------|-------|
| 1 | Capture time, version, update level, edition | CR17 (online page restore), CR29 (build) |
| 2 | Database state, recovery model, page verification, last clean CHECKDB | CR15, CR17, CR24, CR25 |
| 3 | Database files and their state | CR1, CR15 |
| 4 | `msdb.dbo.suspect_pages`, with the row count against its 1,000-row limit | CR4 |
| 5 | 35 days of backup history with checksum, damaged and LSN columns | CR16, CR17, CR25, CR26 |
| 6 | Gaps between consecutive log backups | CR18 |
| 7 | `sys.dm_hadr_auto_page_repair` (SQL Server 2012 and later) | CR23 |
| 8 | Agent alerts for 823, 824, 825, 829, 832 and for severity 19–25 | CR28 |
| 9 | Matching ERRORLOG lines from the current and previous log | CR1–CR3, CR5, CR15, CR18, CR19 |
| 10 | FILESTREAM and memory-optimized filegroups, disabled indexes, and nonclustered indexes on another filegroup than their table, in the current database | CR6, CR14 |

### Usage

```
sqlcmd -S <server> -E -d <database> -i skills/sqlcorruption-review/scripts/capture-corruption-evidence.sql -o corruption_evidence.txt -W
```

1. Run it in the damaged database if that database is online, otherwise in `master`. Only section 10 depends on the current database.
2. In an availability group, run it on every replica. Each one has its own backup history, alerts, suspect pages and repair rows.
3. Add the complete CHECKDB output. If there is none, run this in a quiet period and keep the whole file:

```
sqlcmd -S <server> -E -Q "DBCC CHECKDB (N'<database>') WITH NO_INFOMSGS" -o checkdb_output.txt
```

### What it cannot tell you

- **Whether the database is healthy.** Empty results in sections 4 and 9 mean only that no damaged page has been read and logged.
- **Whether a backup file still exists or restores.** `msdb` records that a backup was taken. Check the files, and prove one clean by restoring it elsewhere and running CHECKDB on it.
- **Backups made on another replica or kept only by another tool.** A gap in section 6 can be a log backup recorded somewhere else.
- **What was checked.** `LastGoodCheckDbTime` is a date, not a list of options. Look at the job's command too.

### Requires

`VIEW SERVER STATE` (SQL Server 2019 and earlier) or `VIEW SERVER PERFORMANCE STATE`
(SQL Server 2022 and later); `VIEW ANY DEFINITION` for file metadata; `db_datareader` in
`msdb`; and for the ERRORLOG section, `securityadmin`, `VIEW SERVER STATE`, or
`VIEW ANY ERROR LOG` on SQL Server 2022 and later. Use a dedicated least-privilege login
rather than `sa`. A section without permission prints an error and the rest still run.

The output contains server names, file paths and database names. Redact it first with
`skills/mssql-performance-review/scripts/redact_artifact.py` if it will leave your
organisation.
