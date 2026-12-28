## Corruption Analysis

**Input:** `nonclustered-index-damage.txt` — HBR-SQL02, SQL Server 2019 Enterprise, captured Tue 2026-11-17 08:20

### Summary
- Damage: nonclustered index only — `IX_ShipmentLine_CarrierId` (index ID 4) on `dbo.ShipmentLine`, 1 page, database HarborOrders
- Data at risk: none. The table and its clustered index have no errors
- Recommended path: recreate index 4. The database stays online in `MULTI_USER`
- Repair gate: NOT NEEDED
- Do this now: cancel tonight's `REPAIR_ALLOW_DATA_LOSS`
- 3 Critical, 5 Warnings, 1 Info

### Evidence Quality
| Source | Covers | Gaps |
|--------|--------|------|
| CHECKDB, 2026-11-15 23:00 | Full check, no reduced-coverage option, ran to the end (44 min 51 s) | One run only |
| Capture script, 2026-11-17 08:20 | State, suspect pages, backups, alerts, ERRORLOG | Storage and Windows logs |

### Damage Map
| Object | Index ID | Pages | Errors | Class | Data lost if repaired |
|--------|----------|-------|--------|-------|-----------------------|
| `dbo.ShipmentLine` | 4 (`IX_ShipmentLine_CarrierId`) | (1:48213) | 8939, 8928, 8976, 8978 | Nonclustered index | None — the index is a copy |

The four errors describe one page. 8976 and 8978 are its neighbours reporting the broken links.

### Recovery Options
| Option | Viable | Evidence | Data loss | Downtime |
|--------|--------|----------|-----------|----------|
| Recreate the index | Yes | Every error is on index ID 4 | None | None for the database; queries that use the index run slower until it is back |
| Page restore | Yes | FULL recovery, no log gaps, full backup of 2026-11-15 with checksum | None | Online on Enterprise edition |
| Full restore | Yes | Same backups | None if the tail of the log is captured | Hours; not justified |
| Other copies | No | Standalone server | — | — |
| Salvage | Not needed | The table is intact | None | — |
| `REPAIR_ALLOW_DATA_LOSS` | Not needed | See C1 | None expected here, but it is not controlled | Single-user mode for the whole run |

### Critical Issues

**[C1] Data-loss repair planned for damage that does not need it** (CR20, CR22)
- **Observed:** The plan for 19:00 runs `REPAIR_ALLOW_DATA_LOSS`. CHECKDB prints that as the minimum repair level, but all 4 errors are on index ID 4. The files have not been copied and the application owner has not been asked.
- **Impact:** The repair takes the whole database to single-user mode, with no copy to go back to, to fix something that one index rebuild fixes online.
- **Fix:** Cancel it. Recreate the index (W1).

**[C2] Page checksum failure on the data file** (CR1, CR4)
- **Observed:** Msg 824 on 2026-11-15 23:12:26 for page (1:48213) in `E:\Data\HarborOrders.mdf`. `suspect_pages` has the same page as event type 2 with 3 errors.
- **Impact:** The page changed after SQL Server wrote it. The full backup on 2026-11-15 at 02:22 used a checksum and is not marked damaged, so the page was probably still good then, and went bad in the 21 hours before CHECKDB read it. Recreating the index does not fix the storage.
- **Fix:** Give the storage team the times, file and offsets from C2 and C3. Check the Windows System log, controller firmware and filter drivers (`fltmc`). HarborAudit was clean on 2026-11-15 23:58; check any other database on volume E: as well.

**[C3] Read retry warning four days earlier on the same file** (CR2)
- **Observed:** Msg 825 on 2026-11-12 04:10:09 for `E:\Data\HarborOrders.mdf`. Offset `0x0000000fa3a000` is page (1:32029), a different page from C2. The same file later had an 824, so this is Critical.
- **Impact:** Two pages on one file in four days point at the storage, not at a single bad write. The early warning was missed because of W5.
- **Fix:** Treat C2 and C3 as one storage incident. Plan to move the file to other storage if the storage team finds nothing.

### Warnings

**[W1] Nonclustered index page damaged** (CR9)
- **Observed:** Page (1:48213) of `IX_ShipmentLine_CarrierId`: not unique, not a primary key, `PAGE` compression, 1,380 MB.
- **Impact:** Queries that read this page fail with 824. No row is lost. The index enforces nothing, so no duplicate can enter while it is missing.
- **Fix:** Disable and rebuild it with the compression stated (see Commands). Do not run a plain online rebuild, because it can read the damaged copy.

**[W2] Last clean CHECKDB is 9 days old** (CR24)
- **Observed:** HarborOrders `last_good_checkdb` is 2026-11-08 23:41. The weekly job ran on time and failed because of the damage.
- **Impact:** 9 days is above the 7-day Warning level.
- **Fix:** A clean run after the index is rebuilt clears this.

**[W3] Log backups have no checksum** (CR25)
- **Observed:** 336 of 336 hourly log backups have `has_backup_checksums = 0`. Both full backups have a checksum.
- **Impact:** A damaged log backup would be found only when it is restored.
- **Fix:** Add `WITH CHECKSUM` to the log backup job.

**[W4] Backup retention barely reaches clean data** (CR26)
- **Observed:** Retention is 14 days. The oldest full backup, 2026-11-08 02:21, is only 21 hours older than the last clean CHECKDB.
- **Impact:** One more missed weekly check, and no retained full backup would predate the last clean check.
- **Fix:** Keep the 2026-11-08 and 2026-11-15 backups and their logs until this is closed. Then extend retention to at least 21 days.

**[W5] Nothing alerts on error 825** (CR28)
- **Observed:** Alerts exist for severity 19–25, each with one operator. They catch 823 and 824 (severity 24). No alert has message ID 825, which is severity 10.
- **Impact:** The warning on 2026-11-12 reached nobody.
- **Fix:** Add an alert for message 825. Also add 829 and 832 by number.

### Info

**[I1] Page restore is available as a fallback** (CR17)
- **Observed:** FULL recovery, no log chain gaps, clean full backup, ordinary index page, Enterprise edition.
- **Impact:** If the rebuild fails, or CHECKDB later finds table damage, there is a route with no data loss.
- **Fix:** None needed now.

### Remediation Priority
| # | Action | Addresses | Effect | Risk | Rollback |
|---|--------|-----------|--------|------|----------|
| 1 | Cancel tonight's repair | C1 | Avoids an outage | None | — |
| 2 | Protect the 2026-11-08 and 2026-11-15 backups from cleanup | W4 | Keeps the fallback | Disk space | Turn cleanup back on |
| 3 | Open the storage investigation | C2, C3 | Finds the cause | None | — |
| 4 | Disable and rebuild index 4 | W1 | Removes the damaged page | Slower CarrierId queries during the build; build I/O | Rebuild again from the script |
| 5 | Run a full CHECKDB | W2 | Confirms the fix | I/O load for about 45 minutes | Cancel the check |
| 6 | Add the alerts and log backup checksums | W3, W5 | Earlier warning next time | None | Remove them |

### Commands

Review before running.

```sql
USE [HarborOrders];
-- Two separate statements. One transaction would block the table until the commit.
ALTER INDEX [IX_ShipmentLine_CarrierId] ON [dbo].[ShipmentLine] DISABLE;
ALTER INDEX [IX_ShipmentLine_CarrierId] ON [dbo].[ShipmentLine]
    REBUILD WITH (DATA_COMPRESSION = PAGE, ONLINE = ON);  -- safe online only because the damaged copy is gone
```

```sql
DBCC CHECKDB (N'HarborOrders') WITH NO_INFOMSGS;
```

### Passed Checks
CR3 (no 832 in the two logs searched), CR5 (final totals present), CR6 (no reduced-coverage option, no disabled indexes), CR8, CR10, CR11, CR12, CR13 (no such errors), CR14 (no FILESTREAM or memory-optimized filegroup), CR15 (ONLINE), CR16 (full backup of 2026-11-08 predates the last clean check), CR18 (no gaps), CR19 (no rebuilt log)

### Not Assessed
| Check | Missing evidence | How to get it |
|-------|------------------|---------------|
| CR7 | Only one CHECKDB run since the damage | The run in step 5 |
| CR29 | No history of earlier incidents in the input | Ask the team; search older ERRORLOG files |

Not applicable: CR21 (no repair has been run), CR23 and CR27 (standalone server).

> Analyzed by: `sqlcorruption-review` (CR1–CR29)

---
*Analyzed by: Claude Opus 5.6 · 2026-12-28*
