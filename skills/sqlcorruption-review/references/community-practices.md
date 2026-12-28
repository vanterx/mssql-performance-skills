# Community Practice Digest — Corruption

Field practice from people who have recovered many damaged databases, and the rules this skill takes from it. Technical claims were checked against Microsoft Learn before they became checks. Where a claim comes only from the community, it is labelled here and in the check.

Load this file when the user asks *why* a rule exists, how often to run CHECKDB, or why this skill disagrees with an article they have read.

Much of the core writing dates from 2007 to 2016. The recovery principles have not changed. Version-specific statements in those articles have, and `SKILL.md` follows current Microsoft Learn for them.

---

## 1. The order these sources agree on

1. Do not make it worse: no detach, no restart as a fix, no deleted log, no hurried repair.
2. Keep the backups and the evidence.
3. Find out what is damaged, by index ID, before choosing a fix.
4. Use the fix that loses the least: recreate an index, restore pages, restore files or the database.
5. Repair with data loss only when nothing else is left.
6. Find the cause, because it will happen again.

## 2. Practitioner rules this skill encodes

**Do not detach a suspect database, and do not restart SQL Server as a fix.** (Paul Randal, Gail Shaw) Attaching runs into the same problem that made it suspect, so the attach is likely to fail. Microsoft Learn agrees that a suspect database cannot simply be detached. → **CR22**, **CR15**

**Do not attach a damaged database to a newer version.** (Paul Randal) The upgrade can fail and leave files that neither version accepts. → **CR22**

**Do not delete the log.** (Paul Randal) Uncommitted transactions lose their chance to roll back. → **CR19**, **CR22**

**Back up the tail of the log first.** (Paul Randal) It is the only record of the latest work. → **CR18**

**Read the index ID.** (Gail Shaw; Brent Ozar gives the same shortcut) An index ID of 2 or higher is a copy that can be recreated; 0 or 1 is the table. This is the basis of the damage classes. → **CR9**, **CR10**

**Drop and recreate the damaged index.** (Gail Shaw) Shaw warns that "Online index rebuilds (and some of the offline index rebuilds) read the old index", so they hit the same damage. Microsoft Learn says the same. → **CR9**

**Some errors that ask for a data-loss repair cost nothing.** (Gail Shaw) When 8914 or 8964 is the only error, the repair corrects a free-space figure or removes LOB data that has no owner, and loses no further data. Unverified against Microsoft Learn. → **CR8**

**Allocation page damage is a restore.** (Gail Shaw) Dropping an allocation page would discard everything it tracks, so CHECKDB does not repair it. Paul Randal [lists PFS page header corruption as unrepairable](https://www.sqlskills.com/blogs/paul/checkdb-from-every-angle-can-checkdb-repair-everything/), and in a [2019 comment](https://www.sqlskills.com/blogs/paul/the-curious-case-of-emergency-mode-repair/) says there is no repair for PFS corruption, whatever CHECKDB says. His [2018 post](https://www.sqlskills.com/blogs/paul/pfs-corruption-after-upgrading-from-sql-server-2014/) is an exception: a wrong PFS status after an upgrade from SQL Server 2014 is repaired without loss. Unverified against Microsoft Learn. → **CR11**

**Turn off your backup-delete jobs.** (Brent Ozar) You may need a clean full backup from before the damage, plus every log backup since. → **CR26**, **CR16**

**Look at `suspect_pages` before you start a long CHECKDB.** (Brent Ozar) It answers at once and shows how far the damage has spread. → **CR4**

**Emergency-mode repair is the very last resort.** (Paul Randal) It is one-way, it cannot be rolled back, and it can fail. → Safety Rules, **CR19**, **CR20**

**Check every copy.** (Paul Randal) "You have to consistency check *all* copies of the database." A clean secondary tells you nothing about the primary. The same article adds an exception in the other direction: a page damaged in the primary's memory, and then changed and logged, can carry its damage to every copy. → **CR27**, **CR3**

**A backup checksum is not a consistency check.** (Paul Randal) It cannot find a page that was damaged in memory before its checksum was calculated, and it does not test the logic of the data. → **CR25**, **CR3**

**Tie the CHECKDB interval to the backup retention.** (Erik Darling) "The shorter the period of time you keep backups, the more often you need to run DBCC CHECKDB." He suggests weekly as a starting point when backups are kept for two weeks. → **CR24**, **CR26**

**Splitting or offloading CHECKDB is fine, if you can prove what was covered.** (Paul Randal; Brent Ozar Unlimited training) A very large database can be checked in parts over a week, with `CHECKALLOC` and `CHECKCATALOG` included, or on a restored copy. Splitting lengthens the time before damage is found, and checking an AG replica or a SAN-replicated copy does not stand in for checking production. → **CR6**, **CR24**, **CR27**

**Alert on 823, 824, 825 and 829 by number.** (Robert Davis, 31 Days of Disaster Recovery, day 10) Alerts on severity 19–25 alone miss 825, which is severity 10 (Microsoft Learn). → **CR28**

## 3. Where the sources disagree, and what this skill does

| Question | One position | The other | This skill |
|----------|--------------|-----------|------------|
| Where to run CHECKDB in an availability group | A Microsoft support blog (2025) suggests a readable secondary, to protect the primary's workload | Paul Randal: check all copies. Brent Ozar: check where the backups are taken, and test other replicas within about a week | Every copy. If that is not possible, the backup replica and every failover target (CR27) |
| What to do first | Gail Shaw: get a complete CHECKDB result, then decide | Brent Ozar: take quick evidence and protect the backups first, because CHECKDB can run for hours | Both, in order: quick evidence and protection first, then a full CHECKDB before choosing a repair |
| Does emergency repair always make a new log? | Paul Randal's 2019 post lists it as a step | His 2007 post and Microsoft Learn: only when recovery fails because of a damaged log | Microsoft Learn. Either way it is one-way |
| A damaged log file | An archived Microsoft blog detaches the database and uses `ATTACH_REBUILD_LOG` | Paul Randal and Gail Shaw: do not detach. Learn: `ATTACH_REBUILD_LOG` needs a clean shutdown | Do not detach (CR19, CR22) |
| Error 829 | The day-10 article says DBCC cannot repair it | Microsoft Learn's error 3414 page allows a repair that deallocates the page | Restore the page first; repair is possible but loses the page |
| Rebuilding a damaged index | Paul Randal's 2017 article: disable, then rebuild | Gail Shaw and Microsoft Learn: drop and recreate | Either. Both remove the damaged copy before the rebuild reads anything (CR9) |

Speed settings such as `MAXDOP` and trace flags 2528, 2549 and 2562 are left out on purpose. They change how long CHECKDB takes, not what its output means.

## 4. Claims Microsoft Learn does not document

These are used in the checks and carry the label **Unverified against Microsoft Learn** wherever they appear:

- A repair for 8914 alone or 8964 alone loses no further data (CR8). Source: Gail Shaw.
- A PFS page with a damaged header has no working repair, whatever level CHECKDB prints, while a wrong PFS status after an upgrade from SQL Server 2014 is repaired without loss (CR11). Sources: Gail Shaw, Paul Randal.
- A clean CHECKDB older than 7 days is a Warning and a clean CHECKDB older than 14 days is Critical (CR24). This library's choice. It is informed by Paul Randal's "at least once per week", by the weekly advice in the Microsoft support blog, and by the `sp_Blitz` check that looks for a successful check "in the last two weeks".
- `PHYSICAL_ONLY` also moves the last-good date (CR24). Sources: Erik Darling, dbatools. For `CHECKFILEGROUP` the only sources are the dbatools help and a comment by Robert L Davis on Erik Darling's 2015 post, which Darling doubted. Not tested by this library.
- A `CHECKTABLE` rotation, or a check of a restored copy, leaves production's date unchanged (CR24). Sources: SQLPals and a comment by Paul Randal for `CHECKTABLE`; for the restored copy, a reader comment (SteveA, 2016) on Erik Darling's 2015 post, consistent with each database storing its own date.
- Storage damage on one replica is not sent to the others, while damage made in the primary's memory can be (CR27). Source: Paul Randal (2020).
- The 800-row, 30-day, 7-day overlap and 10-page levels in Thresholds Reference. This library's choice.

## 5. Sources

Each page was opened and the points credited to it confirmed on 2026-12-28, except as noted.

- Paul Randal (SQLskills) — [Common bad advice around disaster recovery](https://www.sqlskills.com/blogs/paul/common-bad-advice-around-disaster-recovery/) (2007), [Corruption: last resorts that people try first](https://www.sqlskills.com/blogs/paul/corruption-last-resorts-that-people-try-first/) (2007), [EMERGENCY-mode repair: the very, very last resort](https://www.sqlskills.com/blogs/paul/checkdb-from-every-angle-emergency-mode-repair-the-very-very-last-resort/) (2007), [Myth 27/30: BACKUP WITH CHECKSUM replaces DBCC CHECKDB](https://www.sqlskills.com/blogs/paul/a-sql-server-dba-myth-a-day-2730-use-backup-with-checksum-to-replace-dbcc-checkdb/) (2010), [Backing up the tail of the log](https://www.sqlskills.com/blogs/paul/disaster-recovery-101-backing-up-the-tail-of-the-log/) (2010), [SQL101: Dealing with SQL Server corruption](https://www.sqlskills.com/blogs/paul/sqlskills-sql101-dealing-with-sql-server-corruption/) (2017), [The curious case of emergency-mode repair](https://www.sqlskills.com/blogs/paul/the-curious-case-of-emergency-mode-repair/) (2019), [Whether corruption can propagate to secondary databases](https://www.sqlskills.com/blogs/paul/the-curious-case-of-whether-corruption-can-propagate-to-secondary-databases/) (2020)
- Gail Shaw — [Help, my database is corrupt. Now what?](https://www.sqlservercentral.com/articles/help-my-database-is-corrupt-now-what) (SQLServerCentral, 2009, republished 2010)
- Brent Ozar Unlimited — [What to do when DBCC CHECKDB reports corruption](https://www.brentozar.com/archive/2016/05/dbcc-checkdb-reports-corruption/) (2016), [Can I offload DBCC CHECKDB to another server?](https://www.brentozar.com/archive/2020/05/can-i-offload-dbcc-checkdb-to-another-server/) (2020), [Where to run DBCC on Always On availability groups](https://www.brentozar.com/archive/2012/02/where-run-dbcc-on-alwayson-availability-groups/) (2012), [sp_Blitz: DBCC CHECKDB not run recently](https://www.brentozar.com/blitz/dbcc-checkdb-not-run-recently/) (undated on the page; only the quoted sentence was checked)
- Brent Ozar Unlimited training — [Corruption 2: DBCC CHECKDB for VLDBs](https://www.brentozar.com/training/fundamentals-database-administration/dbcc-checkdb-vldb-30m/) (undated; presented by "Erik"; public transcript read, video not watched)
- Paul Randal — [Consistency checking options for a VLDB](https://www.sqlskills.com/blogs/paul/checkdb-from-every-angle-consistency-checking-options-for-a-vldb/) (2007), [When did DBCC CHECKDB last run successfully?](https://www.sqlskills.com/blogs/paul/checkdb-from-every-angle-when-did-dbcc-checkdb-last-run-successfully/) (2008), [Can CHECKDB repair everything?](https://www.sqlskills.com/blogs/paul/checkdb-from-every-angle-can-checkdb-repair-everything/) (2007), [PFS corruption after upgrading from SQL Server 2014](https://www.sqlskills.com/blogs/paul/pfs-corruption-after-upgrading-from-sql-server-2014/) (2018)
- Erik Darling — [Getting the last good DBCC CHECKDB date](https://www.brentozar.com/archive/2015/08/getting-the-last-good-dbcc-checkdb-date/) (2015, on the Brent Ozar Unlimited site)
- dbatools — [Get-DbaLastGoodCheckDb](https://dbatools.io/Get-DbaLastGoodCheckDb/) (undated)
- SQLPals — [LastGoodCheckDbTime](https://www.sqlservercentral.com/blogs/mssql-database-property-lastgoodcheckdbtime-to-get-the-last-successful-dbcc-checkdb-on-a-database) (2024, syndicated on SQLServerCentral)
- Ola Hallengren — [SQL Server Integrity Check](https://ola.hallengren.com/sql-server-integrity-check.html) (undated; `CheckCommands`, `TimeLimit` and the `dbo.CommandLog` table used as rotation evidence)
- Erik Darling — [How often should I run DBCC CHECKDB?](https://www.brentozar.com/archive/2016/02/how-often-should-i-run-dbcc-checkdb/) (2016, on the Brent Ozar Unlimited site)
- Robert Davis — [31 Days of Disaster Recovery, day 10: Monitoring for corruption errors](https://www.sqlservercentral.com/blogs/day-10-of-31-days-of-disaster-recovery-monitoring-for-corruption-errors) (2013, syndicated on SQLServerCentral; only the passages on alerts and error 829 were checked)
- Microsoft SQL Server Support blog — [SQL Server database corruption: causes, detection, and some details behind DBCC CHECKDB](https://techcommunity.microsoft.com/blog/sqlserversupport/sql-server-database-corruption-causes-detection-and-some-details-behind-dbcc-che/4460631) (2025)
- Archived Microsoft blog (suhde) — [Database corruption part 5: dealing with log file corruption](https://learn.microsoft.com/en-us/archive/blogs/suhde/database-corruption-part-5-dealing-with-log-file-corruption) (cited for the disagreement above, not followed)
- Microsoft Learn — [Troubleshoot errors reported by DBCC CHECKDB](https://learn.microsoft.com/en-us/troubleshoot/sql/database-engine/database-file-operations/troubleshoot-dbcc-checkdb-errors), [DBCC CHECKDB](https://learn.microsoft.com/en-us/sql/t-sql/database-console-commands/dbcc-checkdb-transact-sql), [DBCC CHECKFILEGROUP](https://learn.microsoft.com/en-us/sql/t-sql/database-console-commands/dbcc-checkfilegroup-transact-sql), [DBCC CHECKTABLE](https://learn.microsoft.com/en-us/sql/t-sql/database-console-commands/dbcc-checktable-transact-sql), [Errors 1450 and 665](https://learn.microsoft.com/en-us/troubleshoot/sql/database-engine/database-file-operations/1450-and-665-errors-running-dbcc-checkdb), [suspect_pages](https://learn.microsoft.com/en-us/sql/relational-databases/system-tables/suspect-pages-transact-sql), [Restore pages](https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/restore-pages-sql-server), [Tail-log backups](https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/tail-log-backups-sql-server), [Automatic page repair](https://learn.microsoft.com/en-us/sql/sql-server/failover-clusters/automatic-page-repair-availability-groups-database-mirroring), [Reorganize and rebuild indexes](https://learn.microsoft.com/en-us/sql/relational-databases/indexes/reorganize-and-rebuild-indexes), [DATABASEPROPERTYEX](https://learn.microsoft.com/en-us/sql/t-sql/functions/databasepropertyex-transact-sql), [Error 5235](https://learn.microsoft.com/en-us/sql/relational-databases/errors-events/mssqlserver-5235-database-engine-error), [Error 3414](https://learn.microsoft.com/en-us/sql/relational-databases/errors-events/mssqlserver-3414-database-engine-error), [Database detach and attach](https://learn.microsoft.com/en-us/sql/relational-databases/databases/database-detach-and-attach-sql-server), [Availability databases in recovery pending or suspect state](https://learn.microsoft.com/en-us/troubleshoot/sql/database-engine/availability-groups/alwayson-availability-databases-recovery-pending-suspect), [Error 8992](https://learn.microsoft.com/en-us/sql/relational-databases/errors-events/mssqlserver-8992-database-engine-error), [Data integrity in Azure SQL Database](https://learn.microsoft.com/en-us/azure/azure-sql/database/data-integrity?view=azuresql-db)

> Community articles are cited for method and emphasis. DMV columns, T-SQL syntax, error meanings and version applicability in `SKILL.md` follow Microsoft Learn.
