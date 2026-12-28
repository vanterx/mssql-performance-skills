# sqlcorruption-review — Check Explanations (CR1–CR29)

Plain-English explanations for all 29 corruption checks. Each entry follows the five-part structure: What it means / How to spot it / Example / Fix options / Related checks. `SKILL.md` carries the triggers, thresholds and safety rules the skill acts on; this file is background and on-demand detail.

Commands here are templates for a person to review and run. Replace every `<placeholder>`, and read the Safety Rules in `SKILL.md` before running anything that restores or repairs.

---

## Contents

- [Before You Start: Reading CHECKDB Output](#before-you-start-reading-checkdb-output)
- [CR1–CR7 — Evidence](#cr1cr7--evidence)
- [CR8–CR14 — Damage](#cr8cr14--damage)
- [CR15–CR23 — Recovery](#cr15cr23--recovery)
- [CR24–CR29 — Prevention](#cr24cr29--prevention)
- [Quick Reference Table](#quick-reference-table)

---

## Before You Start: Reading CHECKDB Output

Read the output in this order.

**1. Did it finish?** The last lines give the totals: `CHECKDB found N allocation errors and N consistency errors in database '...'`. If that line is missing, the check stopped early and the list above it is incomplete (CR5).

**2. What is damaged?** Every error names an object ID and an index ID. The index ID decides most of the outcome:

| Index ID | What it is | What damage means |
|----------|------------|-------------------|
| 0 | Heap: the table itself | Rows are damaged (CR10) |
| 1 | Clustered index: the table itself | Rows are damaged (CR10) |
| 2 or higher | Nonclustered index: a copy of some columns | The copy can be rebuilt (CR9) |

**3. What kind of error is it?**

| Error | Meaning | Check |
|-------|---------|-------|
| 2508 | A row or page count is wrong | CR8 |
| 2511, 2512 | Index keys out of order, or duplicated | CR9 or CR10 by index ID |
| 2570 | A value is outside the range of its data type | CR13 |
| 8914 | Free space recorded wrongly on a PFS page | CR8 if alone |
| 8928, 8939, 8941, 8942, 8944 | A page could not be processed, or its contents fail a test | CR9 or CR10 by index ID |
| 8951, 8952 (detail rows 8955, 8956) | A data row has no matching index row, or the reverse | CR9 |
| 8929, 8961, 8964, 8965 | Off-row (LOB) data is not linked correctly | CR10, or CR8 when 8964 is alone |
| 8976, 8977, 8978, 8980, 8981 | The links between index pages are broken, often because a neighbour is damaged | Same class as the neighbour |
| 8946, 8998 | An allocation page is damaged | CR11 |
| 7984–7988, 8921, 8930 | System table damage, or the check could not start | CR5, CR12 |
| 8992 (with 3851–3858) | System tables contradict each other | CR12 |

**4. Count pages, not errors.** One bad page commonly produces four errors: 8928 and 8939 for the page, then 8976 and 8978 because its neighbours cannot link to it. Eight errors can be two pages.

**5. Read the repair level last.** `repair_allow_data_loss is the minimum repair level` is the lowest option that CHECKDB would accept for these errors. It is not advice to run it, and it is not a promise that it will work.

---

## CR1–CR7 — Evidence

### CR1 — Hard I/O Error or Page Consistency Error (823 / 824)

**What it means:** SQL Server asked for a page and did not get a good one. With 823, Windows returned an error. With 824, Windows reported success, but the page failed SQL Server's own test, such as its checksum. SQL Server had already retried the read before it raised either error.

**How to spot it:**

```
Error: 824, Severity: 24, State: 2.
SQL Server detected a logical consistency-based I/O error: incorrect checksum (expected: 0x7532c420;
actual: 0x320e4240). It occurred during a read of page (1:90417) in database ID 7 at offset
0x0000002c262000 in file 'E:\Data\Claims.mdf'.
```

**Example:** An application reports a failed report query. The ERRORLOG shows an 824 for page (1:90417). Rerunning the report succeeds because it now reads a different index. The page is still damaged. A full CHECKDB finds it, and finds a second damaged page that nobody had read yet.

**Fix options:**
1. Run a full CHECKDB on the database, then on the other databases that share the volume.
2. Give the storage team the exact time, file and offset of each error.
3. Check the Windows System log, storage firmware, multipath and filter drivers (`fltmc`).
4. If more errors appear while you investigate, move the database off the volume first.

**Related checks:** CR2, CR4, CR7, CR28, `/sqlerrorlog-review` E16, `/sqldiskio-review`

### CR2 — Read Succeeded Only After Retry (825)

**What it means:** A read failed, SQL Server tried again, and a later attempt worked. The query finished normally and nobody saw an error. The disk gave a wrong answer and then a right one, which healthy storage does not do.

**How to spot it:**

```
Error: 825, Severity: 10, State: 2.
A read of the file 'E:\Data\Claims.mdf' at offset 0x0000001c9d2000 succeeded after failing 1 time(s)
with error: incorrect checksum (expected: 0x51a7c3d0; actual: 0x51a7c3d2). Additional messages in the
SQL Server error log and system event log may provide more detail.
```

**Example:** Three 825 messages appear over two weeks. No alert fires, because the message is severity 10 and the server's alerts cover severity 19 and above. In week three, the first 824 arrives.

**Fix options:**
1. Raise it with the storage team now, while no data has been lost.
2. Run CHECKDB, and confirm that a recent backup restores cleanly.
3. Create an alert on message 825 by number (CR28).

**Related checks:** CR1, CR28, CR29

### CR3 — Page Changed in Memory (832)

**What it means:** SQL Server recalculated the checksum of an unmodified page in the buffer pool and got a different answer. Something changed the page in memory: a faulty memory module, or software inside the process writing where it should not. The disk is not the suspect.

**How to spot it:**

```
Error: 832, Severity: 24, State: 1.
A page that should have been constant has changed (expected checksum: 1dcb28a7, actual checksum:
68c626bb, database 7, file 'E:\Data\Claims.mdf', page (1:51880)). This usually indicates a memory
failure or other hardware or OS corruption.
```

**Example:** A server logs 832 twice in a day. CHECKDB is clean, because the copies on disk are good. The team closes the ticket. Later, a page is changed in memory while it is being updated, is written to disk with a valid checksum, and the wrong value stays for good.

**Fix options:**
1. Fail over or move the workload to another host.
2. Run the vendor's memory diagnostics, and check the hardware log for corrected memory errors.
3. List modules in the process that are not from Microsoft:

```sql
SELECT name, company, description, file_version
FROM sys.dm_os_loaded_modules
WHERE company IS NULL OR company NOT LIKE N'Microsoft%'
ORDER BY name;
```

**Related checks:** CR7, CR29, `/sqldbconfig-review` B37

### CR4 — Active Rows in suspect_pages

**What it means:** SQL Server records each damaged page it meets in `msdb.dbo.suspect_pages`. The table is a list of known bad pages, and it survives a restart.

**How to spot it:**

```
database_id  file_id  page_id  event_type  error_count  last_update_date
7            1        90417    2           6            2026-11-08 02:41:10
7            1        61022    5           1            2026-09-02 11:15:43
```

Event types 1, 2 and 3 are open problems: an 823 or general 824, a bad checksum, and a torn page. Types 4 (restored), 5 (repaired) and 7 (deallocated by DBCC) are closed.

**Example:** The table has 1,000 rows, nearly all from an incident two years ago. A page that failed last night is not in it, because the table was already full.

**Fix options:**
1. Match the open rows with CHECKDB output to build the page list.
2. After an incident, keep a copy of the closed rows and delete them so the table does not fill up:

```sql
DELETE FROM msdb.dbo.suspect_pages
WHERE event_type IN (4, 5, 7)
  AND last_update_date < DATEADD(DAY, -90, GETDATE());
```

**Related checks:** CR1, CR17, CR23

### CR5 — Consistency Check Did Not Finish

**What it means:** CHECKDB stopped before it had looked at everything. The errors it printed are real, but the list is incomplete. "No errors" from a run that stopped is not a clean result.

**How to spot it:**

```
DBCC CHECKDB (Claims) WITH no_infomsgs executed by CORP\sqlagent terminated abnormally due to
error state 5. Elapsed time: 0 hours 3 minutes 12 seconds.

The operating system returned error 665 to SQL Server during a write at offset 0x00002a3ef76000 in
file 'E:\Data\Claims.mdf_MSSQL_DBCC9'.
```

Microsoft Learn lists the states twice, and the numbers differ. Use the error that came with the message, not the number:

| Cause | State on the CHECKDB page | State on the error 5235 page |
|-------|---------------------------|------------------------------|
| Error 8930: metadata damage | 0 | 1 |
| Error 8967: internal DBCC error | 1 | 2 |
| Metadata damage found by the system table checks (7984–7988) | 3 | 3 |
| Emergency-mode repair failed (7909) | 2 | 4 |
| An assert or access violation | 4 | 5 |
| An unknown error | 5 | 6 |
| An error on the replica | not listed | 7 |

**Example:** A nightly job fails with error 665. The team starts planning a restore. The error is about the hidden snapshot file that CHECKDB creates, which reached a file-system limit on a busy, fragmented volume. The database has no known damage; it has simply not been checked.

**Fix options:**
1. For 112 (disk full), free space on the volume that holds the data files.
2. For 665 or 1450, run at a quieter time, place the files on ReFS, split the data into more and smaller files, use larger growth increments, or check a restored copy on another server. `PHYSICAL_ONLY` makes the error less likely but does not rule it out.
3. Use `WITH TABLOCK` to avoid the snapshot. It takes locks, and it skips some checks (CR6).
4. For Msg 8921, look for a full tempdb first, then treat it as CR12.
5. For Msg 8967 with state 216 after restoring with `CONTINUE_AFTER_ERROR`, rerun with `TABLOCK`.

**Related checks:** CR6, CR12, CR24

### CR6 — Consistency Check With Reduced Coverage

**What it means:** The check finished, but it was told to skip part of the work, or part of the database cannot be checked this way. The result is valid only for what was looked at.

**How to spot it:**

```
DBCC CHECKDB (Claims) WITH physical_only, no_infomsgs executed by CORP\sqlagent found 0 errors
and repaired 0 errors. Elapsed time: 0 hours 22 minutes 40 seconds.
```

| Option or feature | Not checked |
|-------------------|-------------|
| `PHYSICAL_ONLY` | Logical checks, FILESTREAM, data purity |
| `NOINDEX` | Thorough checks of nonclustered indexes on user tables |
| `TABLOCK` | `CHECKCATALOG`, Service Broker data |
| Disabled index | That index |
| Trace flag 2566 | Data purity, unless `DATA_PURITY` is specified |
| Rotation of `CHECKTABLE` runs | Allocation and catalog checks, unless run separately; Service Broker data |
| Rotation of `CHECKFILEGROUP` runs | Catalog checks, unless run separately; Service Broker data; any nonclustered index in a different filegroup from its table |
| Memory-optimized table | The whole table (CR14) |

**Example:** A 6 TB database has a clean `PHYSICAL_ONLY` run every night and has not had a full run for a year. A mismatch between a table and its index would not be reported.

**Fix options:**
1. Keep the frequent `PHYSICAL_ONLY` run and add a full run at a regular interval.
2. Move the full run to a restored copy, which also proves that the backup restores. It does not test production's own storage, so keep `PHYSICAL_ONLY` running there.
3. On Hyperscale, check each table:

```sql
DBCC CHECKTABLE (N'dbo.ClaimHistory') WITH TABLOCK, NO_INFOMSGS;
```

4. For a rotation over several days, run `CHECKALLOC` and `CHECKCATALOG` in every cycle, and confirm that every table was reached. A job with a time limit that starts from the same table each night never reaches the last ones.
5. In a filegroup rotation, run `CHECKTABLE` on each table that has a nonclustered index in another filegroup. Section 10 of the capture script lists them.

**Related checks:** CR14, CR24, CR27

### CR7 — Errors Appear in One Run and Vanish in the Next

**What it means:** The same database gave two different answers. If nothing repaired it in between, the data on the disk was probably good both times and something between the disk and SQL Server is unreliable.

**How to spot it:**

```
Mon 23:00  CHECKDB found 0 allocation errors and 4 consistency errors in database 'Claims'.
Tue 09:30  CHECKDB found 0 allocation errors and 0 consistency errors in database 'Claims'.
```

**Example:** The second run is clean and the ticket is closed as a false alarm. The cause was a failing cache module in the storage controller. Two weeks later, a write passes through it, and that damage is permanent.

**Fix options:**
1. Rule out the harmless explanations: an index rebuild, a dropped table or a page freed between the runs.
2. Test the storage with SQLIOSim, using test files and not the production files.
3. Update the firmware, drivers and multipath software.
4. Move the database to other storage if the errors come back.

**Related checks:** CR1, CR3, CR29

---

## CR8–CR14 — Damage

### CR8 — Counting Errors Only

**What it means:** The data is intact, but some bookkeeping about it is wrong: a row count, the free-space figure for a page, or a piece of LOB data that no row uses any more.

**How to spot it:**

```
Msg 2508, Level 16, State 3, Line 1
The In-row data RSVD page count for object "ClaimNote", index ID 1, partition ID 72057594046382080,
alloc unit ID 72057594052018176 (type In-row data) is incorrect. Run DBCC UPDATEUSAGE.
```

**Example:** CHECKDB reports a single 8914 and says that `repair_allow_data_loss` is needed. The team prepares a full restore over a weekend. Taken alone, that error is a wrong free-space figure.

**Fix options:**
1. For 2508:

```sql
DBCC UPDATEUSAGE (N'<database>') WITH NO_INFOMSGS;
```

2. For 8914 or 8964 with no other error, the repair corrects the figure or removes the orphaned LOB data, and loses no further data. Unverified against Microsoft Learn: this is Gail Shaw's guidance. Take a full backup and copy the files first, and use a planned single-user window.
3. For 8964, find out why the LOB data lost its row, because that step may have removed something useful.

**Related checks:** CR10 (when other errors are present), CR20, CR21

### CR9 — Nonclustered Index Damage Only

**What it means:** The damaged pages belong to an index that copies columns from the table. The table is good, so the index can be created again with nothing lost.

**How to spot it:** Every object error has an index ID of 2 or higher, and the run was complete.

```
Msg 8928, Level 16, State 1, Line 1
Object ID 1013578649, index ID 4, partition ID 72057594044219392, alloc unit ID 72057594049986560
(type In-row data): Page (1:48213) could not be processed. See other errors for details.
...
repair_allow_data_loss is the minimum repair level for the errors found by DBCC CHECKDB (HarborOrders).
```

**Example:** The team sees `repair_allow_data_loss`, takes the application down, and runs it. It works, but it needed single-user mode for an hour. Recreating one index would have kept the database online.

**Fix options:**
1. Script the index, then disable and rebuild it, as two separate statements. The rebuild cannot read the old copy, because disabling removed it:

```sql
ALTER INDEX [IX_ShipmentLine_CarrierId] ON [dbo].[ShipmentLine] DISABLE;
ALTER INDEX [IX_ShipmentLine_CarrierId] ON [dbo].[ShipmentLine]
    REBUILD WITH (DATA_COMPRESSION = PAGE);  -- state the compression again; disabling loses it
```

2. Or drop it and create it from the script. Do not use `DROP_EXISTING = ON` or a plain online rebuild, which can use the damaged index as the source.
3. If the index enforces a primary key or unique constraint, keep writers out until it is back. Putting both statements in one transaction does that, but it blocks the whole table until the commit, even with `ONLINE = ON`. Disabling it also disables the foreign keys that point to it. Turn them on again and check them:

```sql
ALTER TABLE [dbo].[ShipmentCharge] WITH CHECK CHECK CONSTRAINT [FK_ShipmentCharge_ShipmentLine];
```

**Related checks:** CR10, CR20, CR1 (the cause still needs fixing)

### CR10 — Table Data Damage

**What it means:** The damaged pages are the table. In a clustered index, the leaf level is the rows; in a heap, there is nothing else. Repair deallocates pages that it cannot read, and the rows on them are gone.

**How to spot it:**

```
Msg 8939, Level 16, State 98, Line 1
Table error: Object ID 1221579390, index ID 1, partition ID 72057594043301888, alloc unit ID
72057594048675840 (type In-row data), page (1:90417). Test (IS_OFF (BUF_IOERR, pBUF->bstat)) failed.
Values are 133129 and -4.
```

**Example:** One page of a claims table is damaged. Restoring that page from Sunday's backup plus the log backups brings back every row. Running the repair would have removed every row on the page, and the payment rows that refer to them would have been left without a parent.

**Fix options:**
1. Page restore (CR17), then a file or full restore with the tail of the log (CR16, CR18).
2. Take the page from a healthy replica by failing over (CR23).
3. Salvage: copy the rows on either side of the damaged range by clustered key into a new table.

```sql
SELECT * INTO [Salvage].[dbo].[ClaimHistory_low]
FROM [Claims].[dbo].[ClaimHistory]
WHERE ClaimHistoryId < 7204411;      -- last readable key before the damaged page
```

4. Read the missing rows' columns from a nonclustered index that contains them, with an index hint and only the covered columns in the select list.

**Related checks:** CR16, CR17, CR18, CR20

### CR11 — Allocation, Boot or File Header Page Damage

**What it means:** The damaged page describes the file or the database rather than one table. GAM and SGAM pages record which extents are in use, PFS pages record how full each page is, page 0 is the file header, and page 1:9 is the boot page.

**How to spot it:**

```
Msg 8946, Level 16, State 12, Line 1
Table error: Allocation page (1:8088) has invalid PFS_PAGE page header values. Type is 0. Check type,
alloc unit ID and page ID on the page.
Msg 8998, Level 16, State 2, Line 1
Page errors on the GAM, SGAM, or PFS pages prevent allocation integrity checks in database ID 7 pages
from (1:8088) to (1:16175). See other errors for cause.
```

**Example:** The range in Msg 8998 covers 8,088 pages. CHECKDB could not check how they are allocated, so there may be more damage in that range than the output shows.

**Fix options:**
1. Restore the file if the damage is in one file and the log chain is complete; otherwise restore the database.
2. Do not plan around page restore or automatic page repair, because both exclude these pages.
3. Do not rely on the printed repair level. Damaged allocation pages cannot be repaired, and a PFS page with a damaged header has no working repair (Unverified against Microsoft Learn: Gail Shaw and Paul Randal). A wrong PFS status on an intact page is different: for Msg 8948 after an upgrade from SQL Server 2014, Paul Randal reports that repair corrects the status and deletes nothing (Unverified against Microsoft Learn).
4. With no backup, export what can be read into a new database.

**Related checks:** CR12, CR16, CR17

### CR12 — System Table or Metadata Damage

**What it means:** The tables that describe the database, its objects and their columns are damaged or contradict each other. CHECKDB needs them to interpret everything else and cannot repair them.

**How to spot it:**

```
Msg 7985, Level 16, State 2, Line 1
System table pre-checks: Object ID 7. Could not read and latch page (1:147) with latch type SH.
Check statement terminated due to unrepairable error.

Msg 8992, Level 16, State 1, Line 1
Check Catalog Msg 3853, State 1: Attribute (object_id=1977058079) of row (object_id=1977058079,
column_id=1) in sys.columns does not have a matching row (object_id=1977058079) in sys.objects.
```

**Example:** A database upgraded from SQL Server 2000 shows 8992 with 3853. Every backup back to the upgrade has the same error, because someone had deleted a row from `sysobjects` before it. Restoring does not help. Exporting to a new database does.

**Fix options:**
1. If the message names a user object, such as a procedure or type, drop and recreate that object.
2. Restore a backup in which CHECKDB is clean. Test it on another server first.
3. Script the schema and export the data to a new database.
4. For 3853 on SQL Server 2016–2019 with incremental statistics and resumable index operations on the same table, read the Microsoft article on that defect.
5. For 7985 and 8930, no repair exists. If there is no backup, contact Microsoft Support.

**Related checks:** CR5, CR11, CR16

### CR13 — Column Values Out of Range (2570)

**What it means:** The page is readable and its links are good, but one column holds bytes that are not a legal value for its type, such as a `datetime` with an impossible time. SQL Server cannot guess the right value, so repair does not touch it.

**How to spot it:**

```
Msg 2570, Level 16, State 3, Line 1
Page (1:152), slot 0 in object ID 2073058421, index ID 0, partition ID 72057594038321152, alloc unit ID
72057594042318848 (type "In-row data"). Column "SettledAmount" value is out of range for data type
"decimal". Update column to a legal value.
```

**Example:** A bulk import from an old client wrote bad decimals before an upgrade. The first `DATA_PURITY` check after the upgrade finds 40 of them.

**Fix options:**
1. Find the rows with a range test:

```sql
SELECT ClaimId, SettledAmount
FROM dbo.ClaimSettlement
WHERE SettledAmount > 9999999999.99 OR SettledAmount < -9999999999.99;
```

2. Agree the correct value with the data owner, then update the column.
3. If T-SQL cannot find the row, use the page and slot numbers from the message as a last resort, with Microsoft Support.
4. On a database upgraded from before SQL Server 2005, run `DBCC CHECKDB ... WITH DATA_PURITY` once. After a clean run, the check stays on.

**Related checks:** CR6, CR21

### CR14 — Memory-Optimized or FILESTREAM Damage

**What it means:** These two storage types sit outside the ordinary 8 KB pages. CHECKDB does not check memory-optimized tables at all. It checks FILESTREAM links, but its repair removes rows rather than bringing files back.

**How to spot it:**

```
name          type  type_desc
SessionStore  FX    MEMORY_OPTIMIZED_DATA_FILEGROUP
ClaimScans    FD    FILESTREAM_DATA_FILEGROUP
```

**Example:** A clean CHECKDB is reported for a database whose busiest table is memory-optimized. That table was not checked. The evidence for it is the last successful backup of its filegroup.

**Fix options:**
1. For memory-optimized tables, rely on regular backups, which verify the file checksums. If such a backup fails, restore the last good one plus the log.
2. For FILESTREAM, restore the filegroup. `REPAIR_ALLOW_DATA_LOSS` deletes the rows whose files are missing.
3. Exclude the FILESTREAM and memory-optimized containers from antivirus scans and file cleanup tools.

**Related checks:** CR6, CR16, CR25

---

## CR15–CR23 — Recovery

### CR15 — Database Not Online

**What it means:** The state tells you how far SQL Server got. RECOVERY_PENDING means that it could not start recovery, usually because something is missing. SUSPECT means that recovery ran and failed. EMERGENCY is a state that a person sets.

**How to spot it:**

```
name     state_desc
Claims   SUSPECT
Billing  RECOVERY_PENDING

Error: 17204, Severity: 16, State: 1.
FCB::Open failed: Could not open file L:\Log\Billing_log.ldf for file number 2.
OS error: 2(The system cannot find the file specified.).
```

**Example:** Both databases look equally bad on a dashboard. Billing only needs its log drive to be mounted. Claims has a real recovery failure.

**Fix options:**
1. Find the first error for the database in the ERRORLOG.
2. For a missing file, a permission or a full disk, correct it and bring the database online:

```sql
ALTER DATABASE [<database>] SET ONLINE;
```

3. For SUSPECT, take a tail-log backup before anything else (CR18), then plan the restore.
4. Do not set EMERGENCY before the tail-log backup, because no backup is allowed in that state.
5. In an availability group, a restore is refused while the database is a member (Msg 3104). Fail over to a healthy replica, remove the damaged copy, then add it back and re-seed. A forced failover can lose data. If no other replica works, drop the availability group, then recover.

**Related checks:** CR16, CR18, CR19, CR22

### CR16 — No Backup Known to Be Clean

**What it means:** A backup copies damaged pages along with good ones. A recent backup is useful only if it was taken before the damage, and the only proof is a restore followed by CHECKDB.

**How to spot it:**

```
type  backup_finish_date    has_backup_checksums  is_damaged
D     2026-11-01 02:38:51   1                     0
D     2026-11-08 02:41:10   1                     1
```

**Example:** The newest full backup contains the damage. The full backup from a week before does not. With every log backup since then, restoring the older one brings the database to the present with nothing lost.

**Fix options:**
1. Restore the candidate under another name on another server, and check it:

```sql
RESTORE DATABASE [Claims_check]
FROM DISK = N'\\backup01\sql\Claims_full_20261101.bak'
WITH MOVE N'Claims' TO N'F:\Check\Claims_check.mdf',
     MOVE N'Claims_log' TO N'F:\Check\Claims_check.ldf',
     CHECKSUM, STATS = 5;

DBCC CHECKDB (N'Claims_check') WITH NO_INFOMSGS;
```

2. If the candidate is clean, use it as the base for a page, file or full restore.
3. If no clean backup exists, look for other copies: replicas, log shipping, a test environment, storage snapshots.

**Related checks:** CR17, CR18, CR25, CR26

### CR17 — Page Restore Possible

**What it means:** SQL Server can restore single pages from a backup and use the log to bring them up to date. The rest of the database is not touched, and no rows are lost.

**How to spot it:** All of these are true:

```
Pages       ordinary data or index pages, not GAM/SGAM/PFS, page 0 or page 1:9
Recovery    FULL (under BULK_LOGGED, switch to FULL and try a log backup first)
Backups     a clean full (or file) backup, and every log backup since then
Filegroup   read/write
```

**Example:** Two damaged pages in a 900 GB database. A full restore takes seven hours. A page restore reads the same backup but writes two pages, and on Enterprise edition the other tables stay available.

**Fix options:**
1. Restore the pages, then the logs, then one last log backup taken after the pages were restored:

```sql
RESTORE DATABASE [Claims] PAGE = '1:90417, 1:112804'
FROM DISK = N'\\backup01\sql\Claims_full_20261101.bak'
WITH CHECKSUM, NORECOVERY;

RESTORE LOG [Claims] FROM DISK = N'\\backup01\sql\Claims_log_1.trn' WITH NORECOVERY;
-- repeat for every log backup, in order

BACKUP LOG [Claims] TO DISK = N'\\backup01\sql\Claims_log_final.trn' WITH CHECKSUM;
RESTORE LOG [Claims] FROM DISK = N'\\backup01\sql\Claims_log_final.trn' WITH RECOVERY;
```

2. On other editions the restore is offline. Take the tail-log backup with `NORECOVERY` first, restore the pages `WITH NORECOVERY`, apply every log backup, then restore the tail-log backup `WITH RECOVERY`. Do not take a second log backup.
3. When many pages in one file are damaged, restore the file.
4. Run CHECKDB afterwards.

**Related checks:** CR10, CR11, CR16, CR18

### CR18 — Log Chain Broken or Tail of the Log Not Captured

**What it means:** Log backups work as a chain: each one starts where the last one ended. One missing link stops the restore there. The tail is the part of the log that has not been backed up yet, and it is the only record of the most recent work.

**How to spot it:**

```
type  backup_finish_date    first_lsn          last_lsn
L     2026-11-05 20:00:14   8812000004410001   8830000001920001
L     2026-11-08 20:00:11   8851000000370001   8874000002260001   <- starts after the previous one ended
```

**Example:** Someone switched the database to SIMPLE to shrink the log and then switched it back. Log backups ran again after the next full backup, so the job looked healthy. The chain from the older, clean full backup ends at the switch.

**Fix options:**
1. Capture the tail before any restore. Use `NORECOVERY` if the database is online:

```sql
BACKUP LOG [Claims] TO DISK = N'\\backup01\sql\Claims_tail.trn' WITH NORECOVERY, CHECKSUM;
```

   Use `NO_TRUNCATE` if the data files are damaged or the database cannot start:

```sql
BACKUP LOG [Claims] TO DISK = N'\\backup01\sql\Claims_tail.trn' WITH NO_TRUNCATE;
```

2. For a gap, look for the missing log backup on other replicas and in other tools.
3. If the gap is real, restore to its start as a second copy and take the damaged rows from there.
4. In BULK_LOGGED, a tail that contains minimally logged work cannot be backed up when the data files are unreadable.

**Related checks:** CR16, CR17, CR22

### CR19 — Transaction Log Damaged or Rebuilt

**What it means:** SQL Server uses the log to finish or undo work that was in progress. If the log is thrown away and a new one is made, half-finished transactions stay half finished, and nothing marks them.

**How to spot it:**

```
Warning: The log for database 'Claims' has been rebuilt. Transactional consistency has been lost. The
RESTORE chain was broken, and the server no longer has context on the previous log files, so you will
need to know what they were. You should run DBCC CHECKDB to validate physical consistency.
```

**Example:** After a rebuild, CHECKDB is clean and the database goes back into service. A transfer had been debited but not credited when the server stopped. CHECKDB cannot see that, because both rows are valid.

**Fix options:**
1. If a clean backup exists, restore it instead.
2. If not, run CHECKDB and then check the constraints:

```sql
DBCC CHECKCONSTRAINTS WITH ALL_CONSTRAINTS, NO_INFOMSGS;
```

3. Have the data owner reconcile totals and recent transactions.
4. Take a full backup at once, because the old chain is unusable.
5. `ATTACH_REBUILD_LOG` works only when the database was shut down cleanly.

**Related checks:** CR15, CR18, CR21, CR22

### CR20 — Data-Loss Repair Proposed While Something Better Is Available

**What it means:** `REPAIR_ALLOW_DATA_LOSS` makes the database consistent by removing what does not fit. It is a way to open a database that has no backup, not a way to recover data.

**How to spot it:**

```
Plan for tonight:
1. ALTER DATABASE HarborOrders SET SINGLE_USER
2. DBCC CHECKDB (HarborOrders, REPAIR_ALLOW_DATA_LOSS)
3. Back to MULTI_USER, tell the business it is fixed
```

**Example:** The only damage is in one nonclustered index, and a clean full backup exists. Two better routes are available, and the plan mentions neither.

**Fix options:**
1. Use the better route: recreate the index (CR9), page restore (CR17), or restore (CR16).
2. If all three gate conditions are met, try the repair on a copy first. On the real database, use a transaction so that the result can be refused:

```sql
ALTER DATABASE [<database>] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
BEGIN TRANSACTION;
DBCC CHECKDB (N'<database>', REPAIR_ALLOW_DATA_LOSS) WITH NO_INFOMSGS;
-- compare row counts with the copy before deciding
ROLLBACK TRANSACTION;   -- or COMMIT TRANSACTION when the loss is accepted
```

3. Emergency-mode repair cannot be rolled back. If it fails (Msg 7909), a restore is the only option left.

**Related checks:** CR8, CR9, CR16, CR17, CR21

### CR21 — Follow-Up Missing After a Repair

**What it means:** The repair command finished, but the incident has not. Fixing one error can reveal others, the repair ignores relationships between tables, and the earlier backups no longer match the database.

**How to spot it:**

```
CHECKDB found 0 allocation errors and 8 consistency errors in database 'Claims'.
CHECKDB fixed 0 allocation errors and 8 consistency errors in database 'Claims'.
(no later CHECKDB in the ERRORLOG; user_access_desc = SINGLE_USER)
```

**Example:** The repair removed two pages of claims. The payments for those claims are still there and now refer to rows that no longer exist. Nothing in the repair output says so.

**Fix options:**
1. Run CHECKDB again, and repeat until it is clean.
2. Run `DBCC CHECKCONSTRAINTS` on the tables that were repaired and the tables that refer to them.
3. Compare row counts and key ranges with the restored copy to list what was lost.
4. Take a full backup, return to `MULTI_USER`, and record the cause.
5. If the database is replicated, validate the data between publication and subscription, and reinitialize where it differs. If the repair changed replication metadata tables, remove and reconfigure replication.

**Related checks:** CR20, CR24, CR29

### CR22 — Harmful Action Planned or Taken

**What it means:** Several common reactions make a damaged database harder or impossible to recover.

**How to spot it:**

| Action | Why it hurts |
|--------|--------------|
| Detach a SUSPECT database | It may not attach again |
| Restart to "clear" the state | It does not fix a permanent fault, and it can lose state that would have helped |
| Delete the log file | Consistent recovery is no longer possible |
| Attach to a newer version | The upgrade needs healthy metadata and cannot be undone |
| Repair with no copy of the files | There is no second attempt |
| `chkdsk /f` or `/r` with SQL Server running | It can move or change bytes in open files |

**Example:** A database is SUSPECT because of one bad page. The team detaches it to copy the files, and the attach fails. What was a page restore is now an attempt to get the files recognised at all.

**Fix options:**
1. Stop the action if it has not happened yet.
2. If the database has already been detached or its log deleted, copy every file as it is now before trying anything else.
3. If `chkdsk` is needed, stop SQL Server, copy the files, and then run it.

```
fltmc                      lists the filter drivers in the I/O path (safe)
chkdsk E:                  reports only (safe)
chkdsk E: /f               changes the volume (not while SQL Server is running)
```

**Related checks:** CR15, CR18, CR19, CR20

### CR23 — Automatic Page Repair Failed, or Hides a Storage Fault

**What it means:** In an availability group, a replica that reads a bad page can fetch a good copy from another replica. That protects the data, and it also makes failing storage easy to miss.

**How to spot it:**

```
database_name  file_id  page_id  error_type  page_status  modification_time
Claims         1        44102    2           4            2026-11-02 03:10:22
Claims         1        44119    2           4            2026-11-09 03:12:05
Claims         1        51877    2           5            2026-11-10 03:11:48
```

Status 4 means repaired. Status 5 means that the last attempt failed and SQL Server will try again.

**Example:** Eleven pages are repaired in one week on the same replica. No user noticed. When that replica becomes primary after a failover, its storage serves the workload.

**Fix options:**
1. Find the replica that recorded the rows and investigate its storage.
2. For status 5 on a secondary, remove the database from the group and re-seed it. For a damaged primary, fail over to a healthy replica first, because a restore is refused while the database is in the group (Msg 3104). Header, boot and allocation pages cannot be page-restored either (CR11).
3. Copy the rows somewhere permanent, because the view holds only 100 per database.
4. Tell application owners that a query which hits the page first still gets an 823, 824 or 829 and should be retried.

**Related checks:** CR4, CR27, `/sqlhadr-review`

---

## CR24–CR29 — Prevention

### CR24 — No Recent Clean CHECKDB

**What it means:** The time since the last clean check is how long damage could have gone unnoticed. The longer it is, the further back you need to look for a clean backup.

**How to spot it:**

```sql
SELECT name,
       last_good_checkdb = CONVERT(datetime, DATABASEPROPERTYEX(name, 'LastGoodCheckDbTime'))
FROM sys.databases
WHERE name <> N'tempdb'
ORDER BY last_good_checkdb;
```

A value of 1900-01-01 means that no clean check is recorded. NULL means that the build does not support the property.

The date does not tell you what kind of check ran, or what ran elsewhere:

| What ran | Effect on the date |
|----------|--------------------|
| Full `CHECKDB`, no errors | Updated |
| `CHECKDB WITH PHYSICAL_ONLY`, no errors | Also moves the last-good date, although it was not a full check. Unverified against Microsoft Learn |
| `CHECKFILEGROUP` | Reported to update it; the evidence is weak. Unverified against Microsoft Learn |
| `CHECKTABLE` on every table | Not updated. Unverified against Microsoft Learn |
| `CHECKDB` on a restored copy | Production's date is unchanged. Unverified against Microsoft Learn |

To settle this on your build, compare the date before and after each command on a scratch database.

**Example:** Backups are kept for 14 days and CHECKDB last ran 18 days ago. If the damage happened on day 17, every backup that still exists contains it.

**Fix options:**
1. Run CHECKDB weekly as a starting point, and more often if backups are kept for a short time.
2. For very large databases, run `PHYSICAL_ONLY` often and a full check periodically, or check a restored copy.
3. If checks are spread over several days, keep a record of every run, and judge the age by the oldest run in the last complete cycle.
4. Choose your own limits. This library reports Warning when the last clean CHECKDB is older than 7 days and Critical when a clean CHECKDB is older than 14 days. Unverified against Microsoft Learn: the levels are this library's choice, based on the weekly advice of Paul Randal, Erik Darling and Microsoft's SQL Server Support blog, and on the two-week check in `sp_Blitz`.

**Related checks:** CR6, CR26, CR27

### CR25 — Checksums Missing, or Damaged Backups

**What it means:** Checksums are how SQL Server notices that a page changed on the disk. Without them on the pages, damage is found late. Without them on the backups, damaged pages are copied without a warning.

**How to spot it:**

```
name     page_verify_option_desc      last full: has_backup_checksums  is_damaged
Claims   CHECKSUM                     1                                1
Archive  TORN_PAGE_DETECTION          0                                0
```

**Example:** The backup job uses `CONTINUE_AFTER_ERROR` so that it "always succeeds". It has been reporting success on a backup marked `is_damaged` for three weeks.

**Fix options:**
1. Turn on page checksums. Each page gets one the next time it is written:

```sql
ALTER DATABASE [Archive] SET PAGE_VERIFY CHECKSUM;
```

2. Add checksums to every backup, and let the job fail on a bad page:

```sql
BACKUP DATABASE [Archive] TO DISK = N'\\backup01\sql\Archive_full.bak' WITH CHECKSUM, STATS = 10;
```

3. Remove `CONTINUE_AFTER_ERROR` from routine jobs. Keep it for the last backup before a repair.
4. Keep running CHECKDB, because a checksum does not test the logic of the page.

**Related checks:** CR16, CR24, `/sqldbconfig-review` B14

### CR26 — Retention Too Short to Reach Clean Data

**What it means:** The clean backup you need may be about to be deleted by a job that is working as designed.

**How to spot it:**

```
Last clean CHECKDB          2026-10-25
Oldest full backup          2026-11-01 (not yet proven clean)
Retention                   14 days, cleanup at 01:00
Deleted by the cleanup job  2026-11-16 01:00
```

The oldest full backup is newer than the last clean CHECKDB, so this is Critical even before the cleanup job runs.

**Example:** The incident starts on a Thursday. The team plans the restore for the following Monday. The cleanup job deletes the only undamaged backup early on Monday, before anyone is at work.

**Fix options:**
1. Disable the cleanup job now, and copy the needed files elsewhere:

```sql
EXEC msdb.dbo.sp_update_job @job_name = N'<backup cleanup job>', @enabled = 0;
```

2. Measure the gap from the last clean *full* check. A `PHYSICAL_ONLY` pass does not show that a backup is logically clean.
3. Check retention in every place that applies it: the maintenance job, the backup tool, the storage policy.
4. Later, set the retention so that it always covers a full backup older than the last clean check, plus all of its log backups.

**Related checks:** CR16, CR24

### CR27 — Copies of the Database Not Each Checked

**What it means:** Each replica writes to its own storage. Availability groups send log records and not pages, so damage from one replica's storage stays on that replica, and a clean check on one copy says nothing about the others (Unverified against Microsoft Learn: Paul Randal). Damage that happens in the primary's memory is different and can reach every copy (CR3).

**How to spot it:**

```
Replica       Role       CHECKDB job          Takes backups
CLM-SQL01     PRIMARY    none                 no
CLM-SQL02     SECONDARY  weekly, clean        yes
CLM-SQL03     SECONDARY  none                 no
```

**Example:** CHECKDB runs only on SQL02 to spare the primary. The primary's storage has damaged a page of a table that is rarely read. Nobody finds out until month end.

**Fix options:**
1. Run CHECKDB on every replica, staggered through the week.
2. If that is not possible, check the replica that takes the backups and each failover target, and check the primary through a restored backup taken there.
3. Keep a result history per replica.

**Related checks:** CR23, CR24, `/sqlag-review`

### CR28 — No Agent Alerts for Corruption Errors

**What it means:** The messages reach the ERRORLOG, and nobody reads it. A user reports the problem days or weeks after the first sign.

**How to spot it:**

```
message_id  alert_name          enabled  operators_notified
823         Error 823           1        1
824         Error 824           1        1
825         NULL                NULL     0
```

**Example:** Alerts exist for severity 19 to 25, and the team believes that corruption is covered. Error 825, the earliest warning, is severity 10.

**Fix options:**
1. Create the missing alerts by message number:

```sql
EXEC msdb.dbo.sp_add_alert
    @name = N'Error 825 - read retry', @message_id = 825, @severity = 0,
    @enabled = 1, @delay_between_responses = 60, @include_event_description_in = 1;
EXEC msdb.dbo.sp_add_notification
    @alert_name = N'Error 825 - read retry', @operator_name = N'<operator>', @notification_method = 1;
```

2. Do the same for 823, 824, 829 and 832.
3. Send a test through Database Mail, and make the CHECKDB job notify on failure.

**Related checks:** CR1, CR2, CR24

### CR29 — Corruption Comes Back After a Fix

**What it means:** The earlier fix dealt with the damaged pages and not with what damaged them.

**How to spot it:**

```
2026-08-14  824  page (1:33071)   restored
2026-09-30  824  page (1:33076)   restored
2026-11-12  824  page (1:90417)   open
```

**Example:** Three incidents in three months, all on the same volume. Each was closed when the page was restored. Nobody replaced the failing controller.

**Fix options:**
1. Move the database to other hardware before the next repair.
2. Restore the clean full backup and all the logs on a different server. If the damage appears there too, suspect a product defect rather than a storage fault, and open a case with Microsoft Support.
3. Compare the build with the latest cumulative update, and read its fix list for corruption fixes.
4. Open a case with Microsoft Support, and keep the backups, the log and the dump files.

**Related checks:** CR1, CR3, CR7, CR23

---

## Quick Reference Table

| Check | Category | Trigger | Severity |
|-------|----------|---------|----------|
| CR1 | Evidence | Msg 823 or 824 | Critical |
| CR2 | Evidence | Msg 825 | Warning / Critical with 823 or 824 on the same file |
| CR3 | Evidence | Msg 832 | Critical |
| CR4 | Evidence | `suspect_pages` event types 1–3, or ≥ 800 rows | Critical / Warning / Info |
| CR5 | Evidence | CHECKDB terminated abnormally, or stopped by OS error 112, 665 or 1450 | Critical / Warning for the OS errors |
| CR6 | Evidence | `PHYSICAL_ONLY`, `NOINDEX`, `TABLOCK`, partial runs or rotations, trace flag 2566, disabled indexes, Hyperscale | Warning / Info for a complete rotation |
| CR7 | Evidence | Errors differ between runs with no fix between them | Critical with 823 or 824 / Warning |
| CR8 | Damage | Only 2508, only 8914, or only 8964 | Warning |
| CR9 | Damage | Every error on index ID ≥ 2 | Warning |
| CR10 | Damage | Any error on index ID 0 or 1 | Critical |
| CR11 | Damage | 8946, 8998, or a GAM, SGAM, PFS, header or boot page | Critical |
| CR12 | Damage | 7984–7988, 8930, 8992, or a system base table | Critical |
| CR13 | Damage | 2570 | Warning |
| CR14 | Damage | Memory-optimized or FILESTREAM filegroup | Critical / Info |
| CR15 | Recovery | SUSPECT, RECOVERY_PENDING, EMERGENCY | Critical |
| CR16 | Recovery | No full backup predates both the damage and the last clean check, or all are damaged | Critical / Warning |
| CR17 | Recovery | Ordinary pages, FULL recovery, clean backup, unbroken chain | Info |
| CR18 | Recovery | LSN gap, switch to SIMPLE, or no tail-log backup | Critical / Warning |
| CR19 | Recovery | Msg 5029, 9004, 3313, 3456, or a rebuilt log | Critical |
| CR20 | Recovery | `REPAIR_ALLOW_DATA_LOSS` proposed with a better route open | Critical |
| CR21 | Recovery | Follow-up steps missing after a repair | Critical / Warning |
| CR22 | Recovery | Detach, restart, log deletion, newer version, repair without copies, `chkdsk` | Critical |
| CR23 | Recovery | Automatic page repair status 4 or 5 | Critical / Warning |
| CR24 | Prevention | Last clean CHECKDB > 7 or > 14 days ago, or never | Warning / Critical |
| CR25 | Prevention | No page or backup checksum, or `is_damaged = 1` | Critical / Warning |
| CR26 | Prevention | Oldest full backup newer than, or < 7 days older than, the last clean check | Critical / Warning |
| CR27 | Prevention | CHECKDB not run on every copy | Warning |
| CR28 | Prevention | 823, 824 or 825 not caught by an enabled alert with an operator | Warning / Critical |
| CR29 | Prevention | New damage after an earlier fix | Critical |
