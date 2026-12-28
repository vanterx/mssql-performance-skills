/*  capture-corruption-evidence.sql — companion capture script for /sqlcorruption-review

    Collects the evidence the skill needs to judge a corruption incident or to
    audit corruption readiness, except the consistency check itself.

    Read-only: it changes no setting, repairs nothing, restores nothing, and
    does NOT run DBCC CHECKDB. Its only writes are to its own temp table.
    Run the consistency check separately and paste its full output as well.

    Usage: run on the affected instance, save the output, and paste it (or the
    file) into /sqlcorruption-review. Section 10 is the only one that looks at a
    single database: run the script in the damaged database if it is online, or
    in master if it is not. In an availability group, run it on every
    replica, because each replica has its own backups, alerts and page repairs.

    Requires: VIEW SERVER STATE (SQL Server 2019 and earlier) or
    VIEW SERVER PERFORMANCE STATE (SQL Server 2022 and later), VIEW ANY
    DEFINITION for file metadata, SELECT on the msdb tables read below
    (db_datareader in msdb covers them), and for section 9 either membership of
    securityadmin, VIEW SERVER STATE, or VIEW ANY ERROR LOG on SQL Server 2022
    and later. A section you have no permission for prints an error; the others
    still run.

    Works on SQL Server 2008 R2 and later. Not for Azure SQL Database, which
    has no msdb history and no user-readable ERRORLOG.
*/

SET NOCOUNT ON;

DECLARE @history_days int = 35;   -- how far back to list backups

/* ------------------------------------------------------------------
   1. Instance and capture time
   ------------------------------------------------------------------ */
PRINT '--- 1. Instance ---';
SELECT  capture_time    = SYSDATETIME(),
        server_name     = @@SERVERNAME,
        product_version = SERVERPROPERTY('ProductVersion'),
        product_level   = SERVERPROPERTY('ProductLevel'),
        update_level    = SERVERPROPERTY('ProductUpdateLevel'),
        edition         = SERVERPROPERTY('Edition');

/* ------------------------------------------------------------------
   2. Database state, page verification, last clean CHECKDB
      (CR15, CR17, CR24, CR25)
      last_good_checkdb is NULL before SQL Server 2016 SP2 / 2017 CU9, and
      1900-01-01 when no clean check has been recorded. On a secondary
      replica it shows the primary's date (CR27).
   ------------------------------------------------------------------ */
PRINT '--- 2. Database state ---';
SELECT  capture_database = DB_NAME(),
        d.database_id,
        d.name,
        d.state_desc,
        d.user_access_desc,
        d.recovery_model_desc,
        d.page_verify_option_desc,
        d.compatibility_level,
        d.create_date,
        last_good_checkdb = CONVERT(datetime, DATABASEPROPERTYEX(d.name, 'LastGoodCheckDbTime')),
        days_since_good_checkdb = DATEDIFF(DAY,
            CONVERT(datetime, DATABASEPROPERTYEX(d.name, 'LastGoodCheckDbTime')), GETDATE())
FROM sys.databases AS d
WHERE d.name <> N'tempdb'
ORDER BY d.database_id;

/* ------------------------------------------------------------------
   3. Database files and their state (CR1, CR15)
   ------------------------------------------------------------------ */
PRINT '--- 3. Database files ---';
SELECT  database_name = DB_NAME(mf.database_id),
        mf.file_id, mf.type_desc, mf.name, mf.physical_name, mf.state_desc,
        size_mb = CONVERT(decimal(18, 1), mf.size / 128.0)
FROM sys.master_files AS mf
ORDER BY mf.database_id, mf.file_id;

/* ------------------------------------------------------------------
   4. Suspect pages (CR4). The table stops recording at 1,000 rows.
   ------------------------------------------------------------------ */
PRINT '--- 4. Suspect pages ---';
SELECT rows_in_table = COUNT(*), row_limit = 1000 FROM msdb.dbo.suspect_pages;

SELECT  database_name = DB_NAME(sp.database_id),
        sp.database_id, sp.file_id, sp.page_id, sp.event_type,
        event_type_desc = CASE sp.event_type
            WHEN 1 THEN '823, or 824 other than checksum or torn page'
            WHEN 2 THEN 'bad checksum'
            WHEN 3 THEN 'torn page'
            WHEN 4 THEN 'restored'
            WHEN 5 THEN 'repaired'
            WHEN 7 THEN 'deallocated by DBCC'
            ELSE 'other' END,
        sp.error_count, sp.last_update_date
FROM msdb.dbo.suspect_pages AS sp
ORDER BY sp.last_update_date DESC;

/* ------------------------------------------------------------------
   5. Backup history (CR16, CR17, CR25, CR26)
      type: D = full, I = differential, L = log, F = file or filegroup
   ------------------------------------------------------------------ */
PRINT '--- 5. Backup history ---';
SELECT  bs.database_name, bs.type, bs.backup_start_date, bs.backup_finish_date,
        bs.recovery_model, bs.is_copy_only, bs.has_backup_checksums, bs.is_damaged,
        bs.begins_log_chain, bs.has_bulk_logged_data, bs.has_incomplete_metadata,
        bs.first_lsn, bs.last_lsn, bs.checkpoint_lsn, bs.database_backup_lsn,
        bs.server_name, mf.physical_device_name
FROM msdb.dbo.backupset AS bs
LEFT JOIN msdb.dbo.backupmediafamily AS mf ON mf.media_set_id = bs.media_set_id
WHERE bs.backup_finish_date >= DATEADD(DAY, -@history_days, GETDATE())
ORDER BY bs.database_name, bs.backup_finish_date;

/* ------------------------------------------------------------------
   6. Gaps in the log chain (CR18). Any row here is a gap: this log backup
      starts after the previous one ended. Only backups recorded in this
      instance's msdb are visible, so check other replicas and tools too.
   ------------------------------------------------------------------ */
PRINT '--- 6. Log chain gaps ---';
SELECT  cur.database_name,
        previous_finish   = prev.backup_finish_date,
        previous_last_lsn = prev.last_lsn,
        next_first_lsn    = cur.first_lsn,
        next_finish       = cur.backup_finish_date,
        cur.begins_log_chain
FROM msdb.dbo.backupset AS cur
CROSS APPLY (
    SELECT TOP (1) p.backup_finish_date, p.last_lsn
    FROM msdb.dbo.backupset AS p
    WHERE p.database_name = cur.database_name
      AND p.type = 'L'
      AND p.is_copy_only = 0
      AND p.backup_set_id < cur.backup_set_id
    ORDER BY p.backup_set_id DESC
) AS prev
WHERE cur.type = 'L'
  AND cur.is_copy_only = 0
  AND cur.backup_finish_date >= DATEADD(DAY, -@history_days, GETDATE())
  AND cur.first_lsn > prev.last_lsn
ORDER BY cur.database_name, cur.backup_finish_date;

/* ------------------------------------------------------------------
   7. Automatic page repair in availability groups (CR23), SQL Server 2012+
      page_status: 2 = queued, 3 = sent, 4 = repaired, 5 = failed, will retry
      error_type: -1 = 823, 1 = other 824, 2 = bad checksum, 3 = torn page
   ------------------------------------------------------------------ */
PRINT '--- 7. Automatic page repair ---';
IF OBJECT_ID(N'sys.dm_hadr_auto_page_repair') IS NOT NULL
    EXEC sys.sp_executesql N'
        SELECT database_name = DB_NAME(database_id), database_id, file_id, page_id,
               error_type, page_status, modification_time
        FROM sys.dm_hadr_auto_page_repair
        ORDER BY modification_time DESC;';
ELSE
    PRINT 'Not available on this version.';

/* ------------------------------------------------------------------
   8. SQL Server Agent alerts for corruption errors (CR28)
      Severity 19-25 alerts do not catch 825, which is severity 10.
   ------------------------------------------------------------------ */
PRINT '--- 8. Agent alerts ---';
SELECT  wanted.message_id,
        alert_name = a.name,
        a.enabled,
        operators_notified = (SELECT COUNT(*) FROM msdb.dbo.sysnotifications AS n WHERE n.alert_id = a.id),
        a.database_name, a.event_description_keyword,   -- not NULL: the alert covers only part
        a.last_occurrence_date, a.last_occurrence_time, a.occurrence_count
FROM (SELECT 823 AS message_id UNION ALL SELECT 824 UNION ALL SELECT 825
      UNION ALL SELECT 829 UNION ALL SELECT 832) AS wanted
LEFT JOIN msdb.dbo.sysalerts AS a ON a.message_id = wanted.message_id
ORDER BY wanted.message_id;

SELECT  a.name, a.severity, a.enabled, a.database_name, a.event_description_keyword,
        operators_notified = (SELECT COUNT(*) FROM msdb.dbo.sysnotifications AS n WHERE n.alert_id = a.id)
FROM msdb.dbo.sysalerts AS a
WHERE a.severity >= 19
ORDER BY a.severity;

/* ------------------------------------------------------------------
   9. ERRORLOG entries, current log and the one before it (CR1-CR3, CR5,
      CR6, CR15, CR18, CR19, CR24). Raise the upper limit of @log to read older logs.
   ------------------------------------------------------------------ */
PRINT '--- 9. ERRORLOG entries ---';
CREATE TABLE #corruption_errorlog (
    LogDate     datetime,
    ProcessInfo nvarchar(100),
    LogText     nvarchar(max)
);

DECLARE @patterns TABLE (pattern nvarchar(100) NOT NULL);
INSERT INTO @patterns (pattern)
VALUES (N'Error: 823'), (N'Error: 824'), (N'Error: 825'), (N'Error: 829'), (N'Error: 832'),
       (N'incorrect checksum'), (N'torn page'), (N'succeeded after failing'),
       (N'should have been constant'), (N'returned error'), (N'CHECKDB'),
       (N'CHECKTABLE'), (N'CHECKFILEGROUP'), (N'CHECKALLOC'), (N'CHECKCATALOG'),
       (N'has been rebuilt'), (N'Setting database option RECOVERY'),
       (N'Error: 3414'), (N'Error: 9004'), (N'Error: 17204'), (N'Error: 17207'),
       (N'Error: 926'), (N'Error: 945'), (N'Error: 9002'), (N'Error: 3313'), (N'Error: 3456'),
       (N'Error: 8921'), (N'Error: 8930'), (N'Error: 8967'), (N'Error: 17053'),
       (N'Error: 3043'), (N'Error: 3183'), (N'Error: 3189'), (N'Error: 3203'), (N'Error: 3241'),
       (N'logical consistency');

DECLARE @log int = 0, @pattern nvarchar(100);
WHILE @log <= 1
BEGIN
    DECLARE pattern_cursor CURSOR LOCAL FAST_FORWARD FOR SELECT pattern FROM @patterns;
    OPEN pattern_cursor;
    FETCH NEXT FROM pattern_cursor INTO @pattern;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        BEGIN TRY
            INSERT INTO #corruption_errorlog (LogDate, ProcessInfo, LogText)
            EXEC sys.sp_readerrorlog @log, 1, @pattern;
        END TRY
        BEGIN CATCH
            PRINT 'Log ' + CONVERT(varchar(10), @log) + ' not read: ' + ERROR_MESSAGE();
        END CATCH;
        FETCH NEXT FROM pattern_cursor INTO @pattern;
    END;
    CLOSE pattern_cursor;
    DEALLOCATE pattern_cursor;
    SET @log += 1;
END;

SELECT DISTINCT LogDate, ProcessInfo, LogText
FROM #corruption_errorlog
ORDER BY LogDate;

DROP TABLE #corruption_errorlog;

/* ------------------------------------------------------------------
   10. What CHECKDB does not cover in the current database (CR6, CR14)
       Filegroup type FD = FILESTREAM, FX = memory-optimized
   ------------------------------------------------------------------ */
PRINT '--- 10. Coverage limits in the current database ---';
SELECT  database_name = DB_NAME(), fg.name, fg.type, fg.type_desc
FROM sys.filegroups AS fg
WHERE fg.type IN ('FD', 'FX');

SELECT  database_name = DB_NAME(),
        table_name = OBJECT_SCHEMA_NAME(i.object_id) + N'.' + OBJECT_NAME(i.object_id),
        i.name, i.index_id, i.type_desc
FROM sys.indexes AS i
WHERE i.is_disabled = 1
ORDER BY table_name, i.index_id;

-- Nonclustered indexes stored apart from their table. A rotation of
-- DBCC CHECKFILEGROUP runs does not check these.
SELECT  database_name = DB_NAME(),
        table_name  = OBJECT_SCHEMA_NAME(i.object_id) + N'.' + OBJECT_NAME(i.object_id),
        index_name  = i.name,
        index_space = ix_space.name,
        table_space = tbl_space.name
FROM sys.indexes AS i
JOIN sys.indexes AS base ON base.object_id = i.object_id AND base.index_id IN (0, 1)
JOIN sys.data_spaces AS ix_space  ON ix_space.data_space_id  = i.data_space_id
JOIN sys.data_spaces AS tbl_space ON tbl_space.data_space_id = base.data_space_id
WHERE i.index_id > 1
  AND i.data_space_id <> base.data_space_id
  AND OBJECTPROPERTY(i.object_id, 'IsUserTable') = 1
ORDER BY table_name, index_name;
