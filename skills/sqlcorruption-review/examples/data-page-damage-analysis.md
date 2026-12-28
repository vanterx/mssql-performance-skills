## Corruption Analysis

**Input:** `data-page-damage.txt` — MRD-SQL01, SQL Server 2017 Standard, captured Thu 2026-11-12 09:30

### Summary
- Damage: table data — clustered index of `dbo.ClaimHistory`, 2 pages, database MeridianClaims
- Data at risk: the rows on pages (1:90417) and (1:112804)
- Recommended path: salvage. Restore two side copies, take the missing rows from them, and rebuild the table without a repair
- Repair gate: CLOSED — missing: proof that no copy has the rows, copies of the database files, and the data owner's acceptance of the loss
- Do this now: disable the job "Cleanup backups". It deletes the only undamaged full backup on Mon 2026-11-16 at 01:00
- 8 Critical, 1 Warning, 1 Info

### Evidence Quality
| Source | Covers | Gaps |
|--------|--------|------|
| CHECKDB, 2026-11-11 21:00 | Full check, no reduced-coverage option, ran to the end (52 min 19 s) | Disabled indexes and special filegroups not listed |
| Backup history | Full and log backups since 2026-11-01 | Whether the files still exist and restore |
| ERRORLOG | 824 on 2026-11-08, recovery model changes | Storage and Windows logs |

### Damage Map
| Object | Index ID | Pages | Errors | Class | Data lost if repaired |
|--------|----------|-------|--------|-------|-----------------------|
| `dbo.ClaimHistory` | 1 (`PK_ClaimHistory`) | (1:90417), (1:112804) | 8939, 8928, 8976, 8978 for each page (8 in total) | Table data | Every row on both pages |

`IX_ClaimHistory_ClaimId` (index ID 2) has no errors, so it can still list the affected rows.

### Recovery Options
| Option | Viable | Evidence | Data loss | Downtime |
|--------|--------|----------|-----------|----------|
| Page restore from the 2026-11-01 full backup | No | The log chain from it ends on 2026-11-05 20:00:14 | — | — |
| Page restore from the 2026-11-08 full backup | Not for (1:90417); test for (1:112804) | `is_damaged = 1`; the only 824 logged that day is for (1:90417) | — | Offline on Standard edition |
| Full restore to the present | No | No clean backup has an unbroken chain to today | — | — |
| Other copies | No | Standalone server | — | — |
| Salvage from two side copies | Yes, to be proven | Copy A: 2026-11-01 full plus logs to 2026-11-05. Copy B: 2026-11-08 full plus logs to now | Changes to rows on (1:90417) between 2026-11-05 20:00 and 2026-11-08 02:29, if there were any | A short window to swap the table |
| `REPAIR_ALLOW_DATA_LOSS` | Not yet | Gate closed | Every row on both pages | Single-user mode |

### Critical Issues

**[C1] Three planned actions would make this worse** (CR22)
- **Observed:** `chkdsk E: /f` today at lunch with SQL Server running; detach on Saturday 2026-11-14; attach to SQL Server 2022.
- **Impact:** `chkdsk` can change bytes in open database files. A damaged database that is detached may not attach again. The upgrade during the attach needs a healthy database and cannot be undone. The database is ONLINE and mostly usable now, and each of these risks that.
- **Fix:** Cancel all three. Run `chkdsk E:` without a repair option if the storage admin needs a report. Move servers after the damage is fixed, with a backup and restore.

**[C2] The only undamaged full backup is about to be deleted** (CR26)
- **Observed:** The full backup of 2026-11-01 02:38:51 becomes 14 days old on 2026-11-15 at 02:38, so the 01:00 run on Monday 2026-11-16 deletes it, together with the first log backup of its chain. It is also newer than the last clean CHECKDB (2026-10-25).
- **Impact:** After that, no copy of page (1:90417) from before the damage exists.
- **Fix:** Disable the job now. Copy all 11 backup files from 2026-11-01 onward to another location.

**[C3] Two pages of the claim history table are damaged** (CR10)
- **Observed:** 8 consistency errors, all on object 1221579390, index ID 1. Pages (1:90417) and (1:112804) cannot be read.
- **Impact:** These pages hold the rows themselves. Queries that touch them fail with 824; other queries work, which is why the problem looks smaller than it is.
- **Fix:** Follow the salvage path under Commands. List the affected `ClaimHistoryId` values first, from index 2.

**[C4] Page checksum failures on volume E:** (CR1, CR4)
- **Observed:** Msg 824 on 2026-11-08 02:29:47 for (1:90417), offset `0x0000002c262000`, on the night of the weekly full backup. `suspect_pages` has both pages as event type 2, with 6 and 3 errors.
- **Impact:** Page (1:90417) was damaged between the full backup of 2026-11-01, which verified page checksums without an error, and 2026-11-08. The volume is still in use.
- **Fix:** Open a storage investigation with the two offsets. Restore the side copies to a different volume.

**[C5] Log chain broken from 2026-11-05 to 2026-11-08** (CR18)
- **Observed:** The log backup of 2026-11-05 ends at LSN 8830000001920001, and the next one starts at 8851000000370001. ERRORLOG shows recovery set to SIMPLE on 2026-11-06 11:52:40 and back to FULL at 12:07:18. No tail-log backup is planned.
- **Impact:** 15 minutes in SIMPLE ended the chain from the clean full backup. It restarted only with the full backup of 2026-11-08, which is damaged. That is why no page restore can bring (1:90417) to the present.
- **Fix:** Take a log backup now to capture everything since 2026-11-11 20:00. Forbid switching to SIMPLE as a way to shrink the log.

**[C6] The latest full backup is damaged, and the older one is not proven** (CR16, CR25)
- **Observed:** The full backup of 2026-11-08 has `is_damaged = 1`. The job uses `CONTINUE_AFTER_ERROR`, so it reported success. The backup of 2026-11-01 has a checksum and is not marked damaged, but it is newer than the last clean CHECKDB and nobody has restored it.
- **Impact:** The job has hidden this since Sunday. Copy A is likely to be clean, but that is not shown yet.
- **Fix:** Restore the 2026-11-01 backup to another server and run CHECKDB on it before relying on it. Remove `CONTINUE_AFTER_ERROR` from the job.

**[C7] Data-loss repair is in the plan before salvage has been tried** (CR20)
- **Observed:** The plan runs `REPAIR_ALLOW_DATA_LOSS` on the new server if errors remain. They will, because an attach does not fix pages.
- **Impact:** The repair would delete every row on both pages, although most or all of them exist in the side copies.
- **Fix:** Repair gate: CLOSED.

| Condition | State | What would settle it |
|-----------|-------|----------------------|
| Restore is not viable | Partly shown: no restore reaches the present, but side copies are untested | Restore copies A and B and look for the rows |
| Files are copied | Missing | A file copy, taken with the database offline in a planned window |
| The loss is accepted | Missing | The claims data owner's decision, with the list of lost keys |

**[C8] No clean CHECKDB for 18 days** (CR24)
- **Observed:** `last_good_checkdb` is 2026-10-25 22:14, 18 days before the capture. Backups are kept for 14 days.
- **Impact:** Damage could be older than every retained backup. Here the 2026-11-01 checksum suggests that it is not, by luck rather than by design.
- **Fix:** Schedule CHECKDB weekly, and keep backups for at least 21 days.

### Warnings

**[W1] No alert for error 825** (CR28)
- **Observed:** Alerts for 823 and 824 exist, each with one operator. 825, 829 and 832 have none.
- **Impact:** The next early warning would go unseen. The 824 alert should have fired on Sunday, so check that the operator received it.
- **Fix:** Add alerts for 825, 829 and 832, and send a test message.

### Info

**[I1] One page might be restorable, but this is untested** (CR17 is not met: the backup is marked damaged)
- **Observed:** The ERRORLOG has no 824 for (1:112804) on 2026-11-08, and `suspect_pages` last recorded it on 2026-11-11. The chain from the 2026-11-08 backup is unbroken.
- **Impact:** If the page is intact in that backup, copy B has all of its rows up to now. This is an inference, not a finding.
- **Fix:** Check the page's key range in copy B before planning around it.

### Remediation Priority
| # | Action | Addresses | Effect | Risk | Rollback |
|---|--------|-----------|--------|------|----------|
| 1 | Disable "Cleanup backups" and copy the 11 files | C2 | Keeps the only good copy of the rows | Disk space | Turn the job back on |
| 2 | Cancel `chkdsk /f`, the detach and the attach | C1 | Keeps the database usable | None | — |
| 3 | Take a log backup now | C5 | Captures changes since 2026-11-11 20:00 | None | — |
| 4 | Restore copies A and B on another volume, and run CHECKDB on A | C6, I1 | Shows what can be recovered | Disk space | Drop the copies |
| 5 | List the affected keys and compare them with both copies | C3 | Gives the exact loss, if any | None | — |
| 6 | Build a new table from good live rows plus rows from the copies, then swap it in | C3 | Fixes the table without a repair | A write freeze during the swap | Rename the old table back |
| 7 | Drop the old damaged table once the row comparison is accepted | C3 | Lets CHECKDB come back clean | Final for the old table | The side copies and backups |
| 8 | Run CHECKDB and take a new full backup | C6, C8 | New clean baseline | I/O load | — |
| 9 | Finish the storage investigation, or move off volume E: | C4 | Removes the cause | Planned outage | — |
| 10 | Fix the backup job, the retention, the CHECKDB schedule and the alerts | C6, C8, W1 | Prevents a repeat | None | — |

### Commands

Review before running.

```sql
-- 1. Stop backup deletion, then capture the most recent log
EXEC msdb.dbo.sp_update_job @job_name = N'Cleanup backups', @enabled = 0;

BACKUP LOG [MeridianClaims]
TO DISK = N'\\mrd-bak01\sql\MeridianClaims_log_20261112_incident.trn' WITH CHECKSUM;
```

```sql
-- 2. Copy A: the state on 2026-11-05 20:00. Repeat RESTORE LOG for each file from 20261101 to 20261105.
--    Change the logical names if they differ in this database.
RESTORE DATABASE [Claims_CopyA]
FROM DISK = N'\\mrd-bak01\sql\MeridianClaims_full_20261101.bak'
WITH MOVE N'MeridianClaims' TO N'F:\Salvage\Claims_CopyA.mdf',
     MOVE N'MeridianClaims_log' TO N'F:\Salvage\Claims_CopyA.ldf',
     CHECKSUM, NORECOVERY;
RESTORE LOG [Claims_CopyA]
FROM DISK = N'\\mrd-bak01\sql\MeridianClaims_log_20261101.trn' WITH NORECOVERY;
RESTORE DATABASE [Claims_CopyA] WITH RECOVERY;   -- after the last log
DBCC CHECKDB (N'Claims_CopyA') WITH NO_INFOMSGS;
```

```sql
-- 3. Copy B: the damaged full backup, brought up to now. Repeat RESTORE LOG for each file from
--    20261108 to 20261111 and the incident backup, then recover it.
RESTORE DATABASE [Claims_CopyB]
FROM DISK = N'\\mrd-bak01\sql\MeridianClaims_full_20261108.bak'
WITH MOVE N'MeridianClaims' TO N'F:\Salvage\Claims_CopyB.mdf',
     MOVE N'MeridianClaims_log' TO N'F:\Salvage\Claims_CopyB.ldf',
     CONTINUE_AFTER_ERROR, NORECOVERY;
```

```sql
-- 4. All keys, read from the undamaged nonclustered index only. Compare them with the keys that can be
--    read from the clustered index, and with both copies.
SELECT ClaimHistoryId, ClaimId, Status, ChangedOn
FROM [MeridianClaims].[dbo].[ClaimHistory] WITH (INDEX (IX_ClaimHistory_ClaimId))
ORDER BY ClaimHistoryId;
```

No repair command is given, because the repair gate is closed.

### Passed Checks
CR2 and CR3 (no 825 or 832 in the two logs searched), CR5 (final totals present), CR7 (the 2026-11-08 error and the 2026-11-11 run agree), CR8, CR9, CR11, CR12, CR13 (damage is not in these classes), CR15 (ONLINE), CR19 (no rebuilt log)

### Not Assessed
| Check | Missing evidence | How to get it |
|-------|------------------|---------------|
| CR6 | Disabled indexes are not listed; the CHECKDB options themselves are fine | Section 10 of the capture script, run in MeridianClaims |
| CR14 | Filegroup types are not listed | Section 10 of the capture script |
| CR29 | No history of earlier incidents in the input | Ask the team; search older ERRORLOG files |

Not applicable: CR21 (no repair has been run), CR23 and CR27 (standalone server).

> Analyzed by: `sqlcorruption-review` (CR1–CR29)

---
*Analyzed by: Claude Opus 5.6 · 2026-12-28*
