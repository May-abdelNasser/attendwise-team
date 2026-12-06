/* =====================================================================
   AttendWise - FINAL SAFE MIGRATION (CORRECTED)
   SQL Server 2016 SP1+ / T-SQL
   Source schema : attendwise_schema_sqlserver.sql (original)
   NOT EXECUTED DURING REVIEW - test on a disposable copy first.

   GUARANTEES
   ----------
   - No DROP DATABASE, no DROP TABLE of application tables, no DELETE of
     application data. (Only #temp helper tables are dropped.)
   - ONE batch, ONE transaction, TRY/CATCH + XACT_ABORT. Any failed check
     or error rolls everything back (DDL is transactional in SQL Server).
   - No GO after the first statement of the migration batch, so a failed
     validation can never let a later batch run outside the transaction.
   - Every statement that touches a column/table created by this script,
     and every CREATE OR ALTER TRIGGER / VIEW, runs through
     sp_executesql (batch-compile and "first statement in batch" rules).

   KEY DESIGN DECISIONS
   --------------------
   1. Foreign keys / cascade paths (SQL Server error 1785 avoided):
        tasks.course_id            -> courses            NO ACTION
        enrollments.course_id      -> courses            NO ACTION
        task_sections.task_id      -> tasks              CASCADE
        task_sections.section_id   -> sections           NO ACTION
        support_tickets.user_id    -> users              SET NULL
        support_ticket_replies.ticket_id  -> tickets     CASCADE
        support_ticket_replies.author_id  -> users       NO ACTION
        notifications.support_ticket_id   -> tickets     NO ACTION
        submission_files.submission_id    -> submissions CASCADE
        course_departments / course_academic_years       CASCADE (both
          parents are roots with no other path to the link table)
        users.department_id / academic_year_id, courses.doctor_id
                                                         NO ACTION
      Each CASCADE/SET NULL above was checked against the full graph of
      the original schema (courses->sections->tasks/enrollments/
      section_staff, users->*, tasks->*), so no table is reachable from
      one root by two cascading paths.
   2. Backfills are guarded by extended-property markers on
      dbo.task_sections and dbo.submission_files, so a rerun never
      duplicates legacy files or re-adds a legacy section anchor that the
      application later removed. A pre-existing, unmarked, non-empty
      target table is only accepted if it is provably complete; otherwise
      the script stops with the offending rows.
   3. Original submission trigger behaviour is preserved:
        insert : deadline check (50001), enrollment check (50002),
                 ROLLBACK + THROW (original numbers/messages kept)
        update : deadline check (50003) and submitted_at refresh.
      The deadline guard now applies to FILE changes (file_name,
      file_path, size_bytes) or re-pointing task/student, and to
      submission_files rows. Other updates are not blocked.

   ERROR NUMBERS
   -------------
   50001-50003 original submission triggers (kept)
   51xxx       pre-migration validation   52xxx  runtime trigger guards
   53xxx       final in-transaction validation
   ===================================================================== */

USE attendwise;
GO

SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

/* ---------------------------------------------------------------------
   SINGLE MIGRATION BATCH (do not insert GO below this line)
   --------------------------------------------------------------------- */

IF DB_NAME() <> N'attendwise'
BEGIN
    THROW 51000, N'Migration must run against database attendwise.', 1;
END;

IF OBJECT_ID(N'tempdb..#req_cols') IS NOT NULL DROP TABLE #req_cols;
IF OBJECT_ID(N'tempdb..#valchk')   IS NOT NULL DROP TABLE #valchk;

DECLARE @sql   NVARCHAR(MAX);
DECLARE @msg   NVARCHAR(2048);
DECLARE @stamp NVARCHAR(40) = CONVERT(NVARCHAR(40), SYSUTCDATETIME(), 126);

DECLARE @tasksTypeList     NVARCHAR(MAX) = N'''Individual'', ''Group''';
DECLARE @tasksStatusList   NVARCHAR(MAX) = N'''draft'', ''published''';
DECLARE @tasksReminderList NVARCHAR(MAX) = N'''None'', ''24 hours before deadline'', ''48 hours before deadline'', ''1 week before deadline''';
DECLARE @notifTypeList     NVARCHAR(MAX) = N'''new_task'', ''reminder_24h'', ''deadline_changed'', ''submission'', ''deadline'', ''assignment'', ''attention'', ''info'', ''task''';
DECLARE @auditActionList   NVARCHAR(MAX) = N'''login'', ''login_failed'', ''publish_task'', ''edit_task'', ''delete_task'', ''upload_submission'', ''download_submission'', ''csv_import'', ''csv_export'', ''support_ticket_created'', ''support_ticket_reply'', ''support_ticket_status''';

DECLARE @tbl SYSNAME, @col SYSNAME, @vals NVARCHAR(MAX), @cname SYSNAME;
DECLARE @tsMarkerAbsent BIT = 0;
DECLARE @sfMarkerAbsent BIT = 0;

BEGIN TRY

    BEGIN TRANSACTION;

    /* =================================================================
       1. STRUCTURAL PRE-FLIGHT
       ================================================================= */

    CREATE TABLE #req_cols
    (
        kind        VARCHAR(10) NOT NULL,   -- legacy = original schema, new = created by this script
        table_name  SYSNAME     NOT NULL,
        column_name SYSNAME     NOT NULL
    );

    INSERT INTO #req_cols (kind, table_name, column_name) VALUES
    ('legacy', N'users', N'id'), ('legacy', N'users', N'name'), ('legacy', N'users', N'national_id'),
    ('legacy', N'users', N'username'), ('legacy', N'users', N'password_hash'), ('legacy', N'users', N'role'),
    ('legacy', N'users', N'is_active'), ('legacy', N'users', N'created_at'),
    ('legacy', N'password_resets', N'id'), ('legacy', N'password_resets', N'user_id'),
    ('legacy', N'password_resets', N'token_hash'), ('legacy', N'password_resets', N'expires_at'),
    ('legacy', N'password_resets', N'used_at'),
    ('legacy', N'courses', N'id'), ('legacy', N'courses', N'code'), ('legacy', N'courses', N'name'),
    ('legacy', N'sections', N'id'), ('legacy', N'sections', N'course_id'), ('legacy', N'sections', N'name'),
    ('legacy', N'section_staff', N'id'), ('legacy', N'section_staff', N'section_id'), ('legacy', N'section_staff', N'user_id'),
    ('legacy', N'enrollments', N'id'), ('legacy', N'enrollments', N'student_id'), ('legacy', N'enrollments', N'section_id'),
    ('legacy', N'tasks', N'id'), ('legacy', N'tasks', N'section_id'), ('legacy', N'tasks', N'title'),
    ('legacy', N'tasks', N'description'), ('legacy', N'tasks', N'deadline'), ('legacy', N'tasks', N'created_by'),
    ('legacy', N'tasks', N'created_at'), ('legacy', N'tasks', N'updated_at'),
    ('legacy', N'task_attachments', N'id'), ('legacy', N'task_attachments', N'task_id'),
    ('legacy', N'task_attachments', N'file_name'), ('legacy', N'task_attachments', N'file_path'),
    ('legacy', N'task_attachments', N'uploaded_at'),
    ('legacy', N'submissions', N'id'), ('legacy', N'submissions', N'task_id'), ('legacy', N'submissions', N'student_id'),
    ('legacy', N'submissions', N'file_name'), ('legacy', N'submissions', N'file_path'), ('legacy', N'submissions', N'submitted_at'),
    ('legacy', N'notifications', N'id'), ('legacy', N'notifications', N'user_id'), ('legacy', N'notifications', N'task_id'),
    ('legacy', N'notifications', N'type'), ('legacy', N'notifications', N'message'),
    ('legacy', N'notifications', N'is_read'), ('legacy', N'notifications', N'created_at'),
    ('legacy', N'audit_log', N'id'), ('legacy', N'audit_log', N'user_id'), ('legacy', N'audit_log', N'action'),
    ('legacy', N'audit_log', N'target_type'), ('legacy', N'audit_log', N'target_id'),
    ('legacy', N'audit_log', N'ip_address'), ('legacy', N'audit_log', N'created_at'),

    ('new', N'departments', N'id'), ('new', N'departments', N'name'), ('new', N'departments', N'code'),
    ('new', N'academic_years', N'id'), ('new', N'academic_years', N'label'),
    ('new', N'course_departments', N'course_id'), ('new', N'course_departments', N'department_id'),
    ('new', N'course_academic_years', N'course_id'), ('new', N'course_academic_years', N'academic_year_id'),
    ('new', N'task_sections', N'task_id'), ('new', N'task_sections', N'section_id'),
    ('new', N'submission_files', N'id'), ('new', N'submission_files', N'submission_id'),
    ('new', N'submission_files', N'original_name'), ('new', N'submission_files', N'stored_name'),
    ('new', N'submission_files', N'file_path'), ('new', N'submission_files', N'mime_type'),
    ('new', N'submission_files', N'size_bytes'), ('new', N'submission_files', N'created_at'),
    ('new', N'support_tickets', N'id'), ('new', N'support_tickets', N'user_id'), ('new', N'support_tickets', N'name'),
    ('new', N'support_tickets', N'email'), ('new', N'support_tickets', N'category'),
    ('new', N'support_tickets', N'message'), ('new', N'support_tickets', N'status'),
    ('new', N'support_tickets', N'created_at'), ('new', N'support_tickets', N'updated_at'),
    ('new', N'support_ticket_replies', N'id'), ('new', N'support_ticket_replies', N'ticket_id'),
    ('new', N'support_ticket_replies', N'author_id'), ('new', N'support_ticket_replies', N'author_name'),
    ('new', N'support_ticket_replies', N'author_role'), ('new', N'support_ticket_replies', N'message'),
    ('new', N'support_ticket_replies', N'created_at');

    IF EXISTS (SELECT 1 FROM #req_cols r
               WHERE r.kind = 'legacy'
                 AND COL_LENGTH(N'dbo.' + r.table_name, r.column_name) IS NULL)
    BEGIN
        SELECT r.table_name, r.column_name AS missing_original_column
        FROM #req_cols r
        WHERE r.kind = 'legacy'
          AND COL_LENGTH(N'dbo.' + r.table_name, r.column_name) IS NULL;

        THROW 51050, N'Original AttendWise schema is incomplete (table/column missing, see result set). Migration stopped; nothing was changed.', 1;
    END;

    IF EXISTS (SELECT 1 FROM #req_cols r
               WHERE r.kind = 'new'
                 AND OBJECT_ID(N'dbo.' + r.table_name, N'U') IS NOT NULL
                 AND COL_LENGTH(N'dbo.' + r.table_name, r.column_name) IS NULL)
    BEGIN
        SELECT r.table_name, r.column_name AS missing_column_in_existing_table
        FROM #req_cols r
        WHERE r.kind = 'new'
          AND OBJECT_ID(N'dbo.' + r.table_name, N'U') IS NOT NULL
          AND COL_LENGTH(N'dbo.' + r.table_name, r.column_name) IS NULL;

        THROW 51051, N'Partially migrated or foreign table detected: an integrated table already exists with missing columns (see result set). Resolve manually; the script will not guess.', 1;
    END;

    /* =================================================================
       2. LEGACY DATA VALIDATION (read-only, stops with evidence)
       ================================================================= */

    IF EXISTS (SELECT 1 FROM dbo.enrollments e
               LEFT JOIN dbo.sections s ON s.id = e.section_id
               WHERE s.id IS NULL)
    BEGIN
        SELECT e.id, e.student_id, e.section_id
        FROM dbo.enrollments e
        LEFT JOIN dbo.sections s ON s.id = e.section_id
        WHERE s.id IS NULL;

        THROW 51001, N'Unsafe legacy data: enrollment references a missing section.', 1;
    END;

    IF EXISTS (SELECT 1 FROM dbo.tasks t
               LEFT JOIN dbo.sections s ON s.id = t.section_id
               WHERE s.id IS NULL)
    BEGIN
        SELECT t.id, t.section_id, t.title
        FROM dbo.tasks t
        LEFT JOIN dbo.sections s ON s.id = t.section_id
        WHERE s.id IS NULL;

        THROW 51003, N'Unsafe legacy data: task references a missing section.', 1;
    END;

    /* enrollments(student_id, course_id) duplicates (a student in two sections of one course) */
    IF EXISTS (SELECT 1
               FROM dbo.enrollments e
               JOIN dbo.sections s ON s.id = e.section_id
               WHERE EXISTS (SELECT 1
                             FROM dbo.enrollments e2
                             JOIN dbo.sections s2 ON s2.id = e2.section_id
                             WHERE e2.student_id = e.student_id
                               AND s2.course_id  = s.course_id
                               AND e2.id <> e.id))
    BEGIN
        SELECT e.id AS enrollment_id, e.student_id, e.section_id, s.course_id
        FROM dbo.enrollments e
        JOIN dbo.sections s ON s.id = e.section_id
        WHERE EXISTS (SELECT 1
                      FROM dbo.enrollments e2
                      JOIN dbo.sections s2 ON s2.id = e2.section_id
                      WHERE e2.student_id = e.student_id
                        AND s2.course_id  = s.course_id
                        AND e2.id <> e.id)
        ORDER BY e.student_id, s.course_id, e.id;

        THROW 51002, N'Unsafe legacy data: duplicate student/course enrollments (a student is enrolled in several sections of one course). Fix the rows above and rerun.', 1;
    END;

    /* users.email / student_id / staff_id duplicates (only possible if columns already exist) */
    DECLARE uc CURSOR LOCAL FAST_FORWARD FOR
        SELECT v.col FROM (VALUES (N'email'), (N'student_id'), (N'staff_id')) AS v(col);
    OPEN uc;
    FETCH NEXT FROM uc INTO @col;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        IF COL_LENGTH(N'dbo.users', @col) IS NOT NULL
        BEGIN
            SET @msg = N'Duplicate values in users.' + @col + N'. Conflicting rows were returned; migration stopped and rolled back.';
            SET @sql = N'IF EXISTS (SELECT 1 FROM dbo.users WHERE ' + QUOTENAME(@col) + N' IS NOT NULL GROUP BY ' + QUOTENAME(@col) + N' HAVING COUNT(*) > 1)
BEGIN
    SELECT u.id, u.username, u.role, u.' + QUOTENAME(@col) + N' AS duplicated_value
    FROM dbo.users u
    WHERE u.' + QUOTENAME(@col) + N' IN (SELECT ' + QUOTENAME(@col) + N' FROM dbo.users WHERE ' + QUOTENAME(@col) + N' IS NOT NULL GROUP BY ' + QUOTENAME(@col) + N' HAVING COUNT(*) > 1)
    ORDER BY u.' + QUOTENAME(@col) + N', u.id;
    THROW 51005, @m, 1;
END;';
            EXEC sys.sp_executesql @sql, N'@m NVARCHAR(2048)', @m = @msg;
        END;
        FETCH NEXT FROM uc INTO @col;
    END;
    CLOSE uc;
    DEALLOCATE uc;

    /* Existing values vs. the CHECK constraints this script will add.
       Only relevant when the column already exists (rerun / partial state);
       values are never rewritten, the script stops instead.                  */
    CREATE TABLE #valchk
    (
        tbl   SYSNAME       NOT NULL,
        col   SYSNAME       NOT NULL,
        vals  NVARCHAR(MAX) NOT NULL,
        cname SYSNAME       NOT NULL
    );

    INSERT INTO #valchk (tbl, col, vals, cname) VALUES
    (N'tasks',         N'type',     @tasksTypeList,     N'ck_tasks_type'),
    (N'tasks',         N'status',   @tasksStatusList,   N'ck_tasks_status'),
    (N'tasks',         N'reminder', @tasksReminderList, N'ck_tasks_reminder'),
    (N'notifications', N'type',     @notifTypeList,     N'ck_notif_type_final'),
    (N'audit_log',     N'action',   @auditActionList,   N'ck_audit_action_final');

    DECLARE vc CURSOR LOCAL FAST_FORWARD FOR SELECT tbl, col, vals, cname FROM #valchk;
    OPEN vc;
    FETCH NEXT FROM vc INTO @tbl, @col, @vals, @cname;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        IF COL_LENGTH(N'dbo.' + @tbl, @col) IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM sys.check_constraints
                           WHERE name = @cname
                             AND parent_object_id = OBJECT_ID(N'dbo.' + @tbl))
        BEGIN
            SET @msg = N'Unexpected existing value(s) in ' + @tbl + N'.' + @col + N' (see result set). Values are NOT overwritten; review and either clean them or extend the allowed list in this script.';
            SET @sql = N'IF EXISTS (SELECT 1 FROM dbo.' + QUOTENAME(@tbl) + N' WHERE ' + QUOTENAME(@col) + N' IS NULL OR ' + QUOTENAME(@col) + N' NOT IN (' + @vals + N'))
BEGIN
    SELECT ' + QUOTENAME(@col) + N' AS unexpected_value, COUNT(*) AS row_count
    FROM dbo.' + QUOTENAME(@tbl) + N'
    WHERE ' + QUOTENAME(@col) + N' IS NULL OR ' + QUOTENAME(@col) + N' NOT IN (' + @vals + N')
    GROUP BY ' + QUOTENAME(@col) + N';
    THROW 51040, @m, 1;
END;';
            EXEC sys.sp_executesql @sql, N'@m NVARCHAR(2048)', @m = @msg;
        END;
        FETCH NEXT FROM vc INTO @tbl, @col, @vals, @cname;
    END;
    CLOSE vc;
    DEALLOCATE vc;

    /* =================================================================
       3. DEPARTMENTS / ACADEMIC YEARS
       ================================================================= */

    IF OBJECT_ID(N'dbo.departments', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.departments
        (
            id   INT IDENTITY(1,1) NOT NULL CONSTRAINT pk_departments PRIMARY KEY,
            name NVARCHAR(150)     NOT NULL CONSTRAINT uq_departments_name UNIQUE,
            code NVARCHAR(50)      NOT NULL CONSTRAINT uq_departments_code UNIQUE
        );
    END;

    IF OBJECT_ID(N'dbo.academic_years', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.academic_years
        (
            id    INT IDENTITY(1,1) NOT NULL CONSTRAINT pk_academic_years PRIMARY KEY,
            label NVARCHAR(100)     NOT NULL CONSTRAINT uq_academic_years_label UNIQUE
        );
    END;

    /* =================================================================
       4. USERS
       ================================================================= */

    IF COL_LENGTH(N'dbo.users', N'email')            IS NULL ALTER TABLE dbo.users ADD email NVARCHAR(255) NULL;
    IF COL_LENGTH(N'dbo.users', N'phone')            IS NULL ALTER TABLE dbo.users ADD phone NVARCHAR(50) NULL;
    IF COL_LENGTH(N'dbo.users', N'student_id')       IS NULL ALTER TABLE dbo.users ADD student_id NVARCHAR(100) NULL;
    IF COL_LENGTH(N'dbo.users', N'staff_id')         IS NULL ALTER TABLE dbo.users ADD staff_id NVARCHAR(100) NULL;
    IF COL_LENGTH(N'dbo.users', N'department_id')    IS NULL ALTER TABLE dbo.users ADD department_id INT NULL;
    IF COL_LENGTH(N'dbo.users', N'academic_year_id') IS NULL ALTER TABLE dbo.users ADD academic_year_id INT NULL;

    IF COL_LENGTH(N'dbo.users', N'must_change_password') IS NULL
        ALTER TABLE dbo.users ADD must_change_password BIT NOT NULL CONSTRAINT df_users_must_change_password DEFAULT 0;
    IF COL_LENGTH(N'dbo.users', N'settings_new_submissions') IS NULL
        ALTER TABLE dbo.users ADD settings_new_submissions BIT NOT NULL CONSTRAINT df_users_settings_new_submissions DEFAULT 1;
    IF COL_LENGTH(N'dbo.users', N'settings_deadline_alerts') IS NULL
        ALTER TABLE dbo.users ADD settings_deadline_alerts BIT NOT NULL CONSTRAINT df_users_settings_deadline_alerts DEFAULT 1;

    IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'fk_users_department' AND parent_object_id = OBJECT_ID(N'dbo.users'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.users ADD CONSTRAINT fk_users_department FOREIGN KEY (department_id) REFERENCES dbo.departments(id);';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'fk_users_academic_year' AND parent_object_id = OBJECT_ID(N'dbo.users'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.users ADD CONSTRAINT fk_users_academic_year FOREIGN KEY (academic_year_id) REFERENCES dbo.academic_years(id);';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ux_users_email' AND object_id = OBJECT_ID(N'dbo.users'))
    BEGIN
        SET @sql = N'CREATE UNIQUE INDEX ux_users_email ON dbo.users (email) WHERE email IS NOT NULL;';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ux_users_student_id' AND object_id = OBJECT_ID(N'dbo.users'))
    BEGIN
        SET @sql = N'CREATE UNIQUE INDEX ux_users_student_id ON dbo.users (student_id) WHERE student_id IS NOT NULL;';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ux_users_staff_id' AND object_id = OBJECT_ID(N'dbo.users'))
    BEGIN
        SET @sql = N'CREATE UNIQUE INDEX ux_users_staff_id ON dbo.users (staff_id) WHERE staff_id IS NOT NULL;';
        EXEC sys.sp_executesql @sql;
    END;

    /* =================================================================
       5. COURSES (+ shared-course link tables)
       ================================================================= */

    IF COL_LENGTH(N'dbo.courses', N'doctor_id') IS NULL
        ALTER TABLE dbo.courses ADD doctor_id INT NULL;

    IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'fk_courses_doctor' AND parent_object_id = OBJECT_ID(N'dbo.courses'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.courses ADD CONSTRAINT fk_courses_doctor FOREIGN KEY (doctor_id) REFERENCES dbo.users(id);';
        EXEC sys.sp_executesql @sql;
    END;

    IF OBJECT_ID(N'dbo.course_departments', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.course_departments
        (
            course_id     INT NOT NULL,
            department_id INT NOT NULL,
            CONSTRAINT pk_course_departments PRIMARY KEY (course_id, department_id),
            CONSTRAINT fk_course_departments_course
                FOREIGN KEY (course_id) REFERENCES dbo.courses(id) ON DELETE CASCADE,
            CONSTRAINT fk_course_departments_department
                FOREIGN KEY (department_id) REFERENCES dbo.departments(id) ON DELETE CASCADE
        );
    END;

    IF OBJECT_ID(N'dbo.course_academic_years', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.course_academic_years
        (
            course_id        INT NOT NULL,
            academic_year_id INT NOT NULL,
            CONSTRAINT pk_course_academic_years PRIMARY KEY (course_id, academic_year_id),
            CONSTRAINT fk_course_academic_years_course
                FOREIGN KEY (course_id) REFERENCES dbo.courses(id) ON DELETE CASCADE,
            CONSTRAINT fk_course_academic_years_year
                FOREIGN KEY (academic_year_id) REFERENCES dbo.academic_years(id) ON DELETE CASCADE
        );
    END;

    /* =================================================================
       6. ENROLLMENTS  (original: student_id, section_id; both NOT NULL)
       ================================================================= */

    IF COL_LENGTH(N'dbo.enrollments', N'course_id') IS NULL
        ALTER TABLE dbo.enrollments ADD course_id INT NULL;

    /* created_at for legacy rows = migration time (original creation time is unknown) */
    IF COL_LENGTH(N'dbo.enrollments', N'created_at') IS NULL
        ALTER TABLE dbo.enrollments ADD created_at DATETIME2 NOT NULL CONSTRAINT df_enrollments_created_at DEFAULT SYSDATETIME();

    SET @sql = N'
UPDATE e
SET e.course_id = s.course_id
FROM dbo.enrollments e
JOIN dbo.sections s ON s.id = e.section_id
WHERE e.course_id IS NULL;

IF EXISTS (SELECT 1 FROM dbo.enrollments WHERE course_id IS NULL)
BEGIN
    SELECT * FROM dbo.enrollments WHERE course_id IS NULL;
    THROW 51010, N''Enrollment course_id backfill incomplete. Migration rolled back.'', 1;
END;

IF EXISTS (SELECT 1 FROM dbo.enrollments e JOIN dbo.sections s ON s.id = e.section_id WHERE e.course_id <> s.course_id)
BEGIN
    SELECT e.id, e.student_id, e.course_id AS enrollment_course_id, e.section_id, s.course_id AS section_course_id
    FROM dbo.enrollments e JOIN dbo.sections s ON s.id = e.section_id
    WHERE e.course_id <> s.course_id;
    THROW 51011, N''Existing enrollment course/section mismatch detected.'', 1;
END;';
    EXEC sys.sp_executesql @sql;

    IF EXISTS (SELECT 1 FROM sys.columns
               WHERE object_id = OBJECT_ID(N'dbo.enrollments') AND name = N'course_id' AND is_nullable = 1)
    BEGIN
        SET @sql = N'ALTER TABLE dbo.enrollments ALTER COLUMN course_id INT NOT NULL;';
        EXEC sys.sp_executesql @sql;
    END;

    /* NO ACTION on purpose: CASCADE would give courses->enrollments two cascade paths
       (directly, and via sections). Deleting a course still removes enrollments via sections. */
    IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'fk_enrollments_course' AND parent_object_id = OBJECT_ID(N'dbo.enrollments'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.enrollments ADD CONSTRAINT fk_enrollments_course FOREIGN KEY (course_id) REFERENCES dbo.courses(id);';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ux_enrollments_student_course' AND object_id = OBJECT_ID(N'dbo.enrollments'))
    BEGIN
        SET @sql = N'CREATE UNIQUE INDEX ux_enrollments_student_course ON dbo.enrollments (student_id, course_id);';
        EXEC sys.sp_executesql @sql;
    END;

    /* =================================================================
       7. TASKS  (original: section_id NOT NULL stays as legacy anchor)
       ================================================================= */

    IF COL_LENGTH(N'dbo.tasks', N'course_id') IS NULL
        ALTER TABLE dbo.tasks ADD course_id INT NULL;
    IF COL_LENGTH(N'dbo.tasks', N'type') IS NULL
        ALTER TABLE dbo.tasks ADD [type] VARCHAR(20) NOT NULL CONSTRAINT df_tasks_type DEFAULT 'Individual';
    IF COL_LENGTH(N'dbo.tasks', N'status') IS NULL
        ALTER TABLE dbo.tasks ADD [status] VARCHAR(20) NOT NULL CONSTRAINT df_tasks_status DEFAULT 'published';
    IF COL_LENGTH(N'dbo.tasks', N'reminder') IS NULL
        ALTER TABLE dbo.tasks ADD reminder NVARCHAR(50) NOT NULL CONSTRAINT df_tasks_reminder DEFAULT 'None';

    /* Backfill. The original updated_at trigger is disabled for the backfill only,
       otherwise every task's updated_at would be overwritten by the migration. */
    SET @sql = N'
IF EXISTS (SELECT 1 FROM dbo.tasks WHERE course_id IS NULL)
BEGIN
    DECLARE @wasEnabled BIT = 0;
    IF EXISTS (SELECT 1 FROM sys.triggers
               WHERE name = N''trg_tasks_after_update''
                 AND parent_id = OBJECT_ID(N''dbo.tasks'')
                 AND is_disabled = 0)
    BEGIN
        SET @wasEnabled = 1;
        DISABLE TRIGGER dbo.trg_tasks_after_update ON dbo.tasks;
    END;

    UPDATE t
    SET t.course_id = s.course_id
    FROM dbo.tasks t
    JOIN dbo.sections s ON s.id = t.section_id
    WHERE t.course_id IS NULL;

    IF @wasEnabled = 1
        ENABLE TRIGGER dbo.trg_tasks_after_update ON dbo.tasks;
END;

IF EXISTS (SELECT 1 FROM dbo.tasks WHERE course_id IS NULL)
BEGIN
    SELECT * FROM dbo.tasks WHERE course_id IS NULL;
    THROW 51020, N''Task course_id backfill incomplete. Migration rolled back.'', 1;
END;

IF EXISTS (SELECT 1 FROM dbo.tasks t JOIN dbo.sections s ON s.id = t.section_id WHERE t.course_id <> s.course_id)
BEGIN
    SELECT t.id, t.course_id AS task_course_id, t.section_id, s.course_id AS section_course_id
    FROM dbo.tasks t JOIN dbo.sections s ON s.id = t.section_id
    WHERE t.course_id <> s.course_id;
    THROW 51021, N''Existing task course/section mismatch detected.'', 1;
END;';
    EXEC sys.sp_executesql @sql;

    IF EXISTS (SELECT 1 FROM sys.columns
               WHERE object_id = OBJECT_ID(N'dbo.tasks') AND name = N'course_id' AND is_nullable = 1)
    BEGIN
        SET @sql = N'ALTER TABLE dbo.tasks ALTER COLUMN course_id INT NOT NULL;';
        EXEC sys.sp_executesql @sql;
    END;

    /* NO ACTION on purpose (see header): CASCADE would create courses->tasks twice. */
    IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'fk_tasks_course' AND parent_object_id = OBJECT_ID(N'dbo.tasks'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.tasks ADD CONSTRAINT fk_tasks_course FOREIGN KEY (course_id) REFERENCES dbo.courses(id);';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_tasks_type' AND parent_object_id = OBJECT_ID(N'dbo.tasks'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.tasks ADD CONSTRAINT ck_tasks_type CHECK ([type] IN (' + @tasksTypeList + N'));';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_tasks_status' AND parent_object_id = OBJECT_ID(N'dbo.tasks'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.tasks ADD CONSTRAINT ck_tasks_status CHECK ([status] IN (' + @tasksStatusList + N'));';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_tasks_reminder' AND parent_object_id = OBJECT_ID(N'dbo.tasks'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.tasks ADD CONSTRAINT ck_tasks_reminder CHECK (reminder IN (' + @tasksReminderList + N'));';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_tasks_course_deadline' AND object_id = OBJECT_ID(N'dbo.tasks'))
    BEGIN
        SET @sql = N'CREATE INDEX idx_tasks_course_deadline ON dbo.tasks (course_id, deadline);';
        EXEC sys.sp_executesql @sql;
    END;

    /* =================================================================
       8. TASK_SECTIONS (authoritative task -> section mapping)
       ================================================================= */

    IF OBJECT_ID(N'dbo.task_sections', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.task_sections
        (
            task_id    INT NOT NULL,
            section_id INT NOT NULL,
            CONSTRAINT pk_task_sections PRIMARY KEY (task_id, section_id),
            CONSTRAINT fk_task_sections_task
                FOREIGN KEY (task_id) REFERENCES dbo.tasks(id) ON DELETE CASCADE,
            /* NO ACTION: sections->task_sections would otherwise be reachable both
               directly and through sections->tasks->task_sections. */
            CONSTRAINT fk_task_sections_section
                FOREIGN KEY (section_id) REFERENCES dbo.sections(id)
        );
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_task_sections_section' AND object_id = OBJECT_ID(N'dbo.task_sections'))
    BEGIN
        SET @sql = N'CREATE INDEX idx_task_sections_section ON dbo.task_sections (section_id);';
        EXEC sys.sp_executesql @sql;
    END;

    SELECT @tsMarkerAbsent = CASE WHEN EXISTS (SELECT 1 FROM sys.extended_properties
                                               WHERE class = 1
                                                 AND major_id = OBJECT_ID(N'dbo.task_sections')
                                                 AND minor_id = 0
                                                 AND name = N'attendwise_migration_task_sections_backfill')
                                  THEN 0 ELSE 1 END;

    IF @tsMarkerAbsent = 1
    BEGIN
        SET @sql = N'
IF EXISTS (SELECT 1 FROM dbo.task_sections)
BEGIN
    /* table already has content but no marker: accept only if every task is already mapped */
    IF EXISTS (SELECT 1 FROM dbo.tasks t
               WHERE NOT EXISTS (SELECT 1 FROM dbo.task_sections ts WHERE ts.task_id = t.id))
    BEGIN
        SELECT t.id AS unmapped_task_id, t.section_id AS legacy_section_id, t.title
        FROM dbo.tasks t
        WHERE NOT EXISTS (SELECT 1 FROM dbo.task_sections ts WHERE ts.task_id = t.id);
        THROW 51030, N''task_sections is partially populated without a completed-migration marker. Cannot safely resume; resolve the tasks listed above manually.'', 1;
    END;
END
ELSE
BEGIN
    INSERT INTO dbo.task_sections (task_id, section_id)
    SELECT t.id, t.section_id
    FROM dbo.tasks t;
END;';
        EXEC sys.sp_executesql @sql;

        EXEC sys.sp_addextendedproperty
             @name = N'attendwise_migration_task_sections_backfill', @value = @stamp,
             @level0type = N'SCHEMA', @level0name = N'dbo',
             @level1type = N'TABLE',  @level1name = N'task_sections';
    END;

    /* =================================================================
       9. TASK ATTACHMENTS - already part of the original schema, unchanged
       ================================================================= */

    /* =================================================================
       10. SUBMISSIONS + SUBMISSION_FILES
       ================================================================= */

    IF COL_LENGTH(N'dbo.submissions', N'comment')    IS NULL ALTER TABLE dbo.submissions ADD comment NVARCHAR(2000) NULL;
    IF COL_LENGTH(N'dbo.submissions', N'size_bytes') IS NULL ALTER TABLE dbo.submissions ADD size_bytes BIGINT NULL;

    IF OBJECT_ID(N'dbo.submission_files', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.submission_files
        (
            id            INT IDENTITY(1,1) NOT NULL CONSTRAINT pk_submission_files PRIMARY KEY,
            submission_id INT           NOT NULL,
            original_name NVARCHAR(255) NOT NULL,
            stored_name   NVARCHAR(255) NULL,
            file_path     NVARCHAR(500) NOT NULL,
            mime_type     NVARCHAR(100) NULL,
            size_bytes    BIGINT        NULL,
            created_at    DATETIME2     NOT NULL CONSTRAINT df_submission_files_created_at DEFAULT SYSDATETIME(),
            CONSTRAINT fk_submission_files_submission
                FOREIGN KEY (submission_id) REFERENCES dbo.submissions(id) ON DELETE CASCADE
        );
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_submission_files_submission' AND object_id = OBJECT_ID(N'dbo.submission_files'))
    BEGIN
        SET @sql = N'CREATE INDEX idx_submission_files_submission ON dbo.submission_files (submission_id);';
        EXEC sys.sp_executesql @sql;
    END;

    SELECT @sfMarkerAbsent = CASE WHEN EXISTS (SELECT 1 FROM sys.extended_properties
                                               WHERE class = 1
                                                 AND major_id = OBJECT_ID(N'dbo.submission_files')
                                                 AND minor_id = 0
                                                 AND name = N'attendwise_migration_submission_files_backfill')
                                  THEN 0 ELSE 1 END;

    IF @sfMarkerAbsent = 1
    BEGIN
        SET @sql = N'
IF EXISTS (SELECT 1 FROM dbo.submission_files)
BEGIN
    /* content exists but no marker: accept only if no submission is left without a file row */
    IF EXISTS (SELECT 1 FROM dbo.submissions s
               WHERE NOT EXISTS (SELECT 1 FROM dbo.submission_files sf WHERE sf.submission_id = s.id))
    BEGIN
        SELECT s.id AS submission_id, s.task_id, s.student_id, s.file_name, s.file_path
        FROM dbo.submissions s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.submission_files sf WHERE sf.submission_id = s.id);
        THROW 51031, N''submission_files is partially populated without a completed-migration marker. Cannot safely resume without risking duplicate or resurrected files; resolve the submissions listed above manually.'', 1;
    END;
END
ELSE
BEGIN
    DECLARE @wasEnabled BIT = 0;
    IF EXISTS (SELECT 1 FROM sys.triggers
               WHERE name = N''trg_submission_files_after_change''
                 AND parent_id = OBJECT_ID(N''dbo.submission_files'')
                 AND is_disabled = 0)
    BEGIN
        SET @wasEnabled = 1;
        DISABLE TRIGGER dbo.trg_submission_files_after_change ON dbo.submission_files;
    END;

    INSERT INTO dbo.submission_files (submission_id, original_name, stored_name, file_path, mime_type, size_bytes, created_at)
    SELECT s.id, s.file_name, NULL, s.file_path, NULL, s.size_bytes, s.submitted_at
    FROM dbo.submissions s;

    IF @wasEnabled = 1
        ENABLE TRIGGER dbo.trg_submission_files_after_change ON dbo.submission_files;
END;';
        EXEC sys.sp_executesql @sql;

        EXEC sys.sp_addextendedproperty
             @name = N'attendwise_migration_submission_files_backfill', @value = @stamp,
             @level0type = N'SCHEMA', @level0name = N'dbo',
             @level1type = N'TABLE',  @level1name = N'submission_files';
    END;

    /* =================================================================
       11. SUPPORT TICKETS
       ================================================================= */

    IF OBJECT_ID(N'dbo.support_tickets', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.support_tickets
        (
            id         INT IDENTITY(1,1) NOT NULL CONSTRAINT pk_support_tickets PRIMARY KEY,
            user_id    INT           NULL,
            name       NVARCHAR(150) NOT NULL,
            email      NVARCHAR(255) NOT NULL,
            category   NVARCHAR(100) NOT NULL,
            message    NVARCHAR(4000) NOT NULL,
            status     VARCHAR(20)   NOT NULL CONSTRAINT df_support_tickets_status DEFAULT 'open',
            created_at DATETIME2     NOT NULL CONSTRAINT df_support_tickets_created_at DEFAULT SYSDATETIME(),
            updated_at DATETIME2     NOT NULL CONSTRAINT df_support_tickets_updated_at DEFAULT SYSDATETIME(),
            CONSTRAINT fk_support_tickets_user
                FOREIGN KEY (user_id) REFERENCES dbo.users(id) ON DELETE SET NULL,
            CONSTRAINT ck_support_tickets_status
                CHECK (status IN ('open', 'in_progress', 'resolved', 'closed'))
        );
    END;

    IF OBJECT_ID(N'dbo.support_ticket_replies', N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.support_ticket_replies
        (
            id          INT IDENTITY(1,1) NOT NULL CONSTRAINT pk_support_ticket_replies PRIMARY KEY,
            ticket_id   INT            NOT NULL,
            author_id   INT            NULL,
            author_name NVARCHAR(150)  NOT NULL,
            author_role VARCHAR(20)    NULL,
            message     NVARCHAR(4000) NOT NULL,
            created_at  DATETIME2      NOT NULL CONSTRAINT df_support_ticket_replies_created_at DEFAULT SYSDATETIME(),
            CONSTRAINT fk_support_ticket_replies_ticket
                FOREIGN KEY (ticket_id) REFERENCES dbo.support_tickets(id) ON DELETE CASCADE,
            /* NO ACTION: users->support_tickets (SET NULL)->replies (CASCADE) plus
               users->replies (SET NULL) would be two cascade paths. */
            CONSTRAINT fk_support_ticket_replies_author
                FOREIGN KEY (author_id) REFERENCES dbo.users(id)
        );
    END;

    /* =================================================================
       12. NOTIFICATIONS
       ================================================================= */

    IF COL_LENGTH(N'dbo.notifications', N'title') IS NULL
        ALTER TABLE dbo.notifications ADD title NVARCHAR(255) NULL;
    IF COL_LENGTH(N'dbo.notifications', N'sub') IS NULL
        ALTER TABLE dbo.notifications ADD sub NVARCHAR(500) NULL;
    IF COL_LENGTH(N'dbo.notifications', N'support_ticket_id') IS NULL
        ALTER TABLE dbo.notifications ADD support_ticket_id INT NULL;

    SET @sql = N'
UPDATE dbo.notifications
SET title = COALESCE(title, LEFT(message, 255)),
    sub   = COALESCE(sub, N'''')
WHERE title IS NULL OR sub IS NULL;';
    EXEC sys.sp_executesql @sql;

    /* NO ACTION: users->notifications (CASCADE) and users->support_tickets (SET NULL)->notifications
       would be two cascade paths. Tickets are closed, not deleted, by the application. */
    IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'fk_notifications_support_ticket' AND parent_object_id = OBJECT_ID(N'dbo.notifications'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.notifications ADD CONSTRAINT fk_notifications_support_ticket FOREIGN KEY (support_ticket_id) REFERENCES dbo.support_tickets(id);';
        EXEC sys.sp_executesql @sql;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_notif_support_ticket' AND object_id = OBJECT_ID(N'dbo.notifications'))
    BEGIN
        SET @sql = N'CREATE INDEX idx_notif_support_ticket ON dbo.notifications (support_ticket_id) WHERE support_ticket_id IS NOT NULL;';
        EXEC sys.sp_executesql @sql;
    END;

    /* type CHECK: the original named constraint ck_notif_type is replaced by a superset.
       Any OTHER unknown check constraint on [type] stops the migration instead of being dropped. */
    IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_notif_type' AND parent_object_id = OBJECT_ID(N'dbo.notifications'))
        ALTER TABLE dbo.notifications DROP CONSTRAINT ck_notif_type;

    IF EXISTS (SELECT 1 FROM sys.check_constraints cc
               WHERE cc.parent_object_id = OBJECT_ID(N'dbo.notifications')
                 AND cc.name <> N'ck_notif_type_final'
                 AND cc.definition LIKE N'%[[]type]%')
    BEGIN
        SELECT cc.name AS constraint_name, cc.definition
        FROM sys.check_constraints cc
        WHERE cc.parent_object_id = OBJECT_ID(N'dbo.notifications')
          AND cc.name <> N'ck_notif_type_final'
          AND cc.definition LIKE N'%[[]type]%';
        THROW 51060, N'Unknown check constraint(s) on notifications.type found; refusing to drop them silently.', 1;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_notif_type_final' AND parent_object_id = OBJECT_ID(N'dbo.notifications'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.notifications ADD CONSTRAINT ck_notif_type_final CHECK ([type] IN (' + @notifTypeList + N'));';
        EXEC sys.sp_executesql @sql;
    END;

    /* =================================================================
       13. AUDIT LOG action CHECK (same policy as notifications.type)
       ================================================================= */

    IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_audit_action' AND parent_object_id = OBJECT_ID(N'dbo.audit_log'))
        ALTER TABLE dbo.audit_log DROP CONSTRAINT ck_audit_action;

    IF EXISTS (SELECT 1 FROM sys.check_constraints cc
               WHERE cc.parent_object_id = OBJECT_ID(N'dbo.audit_log')
                 AND cc.name <> N'ck_audit_action_final'
                 AND cc.definition LIKE N'%[[]action]%')
    BEGIN
        SELECT cc.name AS constraint_name, cc.definition
        FROM sys.check_constraints cc
        WHERE cc.parent_object_id = OBJECT_ID(N'dbo.audit_log')
          AND cc.name <> N'ck_audit_action_final'
          AND cc.definition LIKE N'%[[]action]%';
        THROW 51061, N'Unknown check constraint(s) on audit_log.action found; refusing to drop them silently.', 1;
    END;

    IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = N'ck_audit_action_final' AND parent_object_id = OBJECT_ID(N'dbo.audit_log'))
    BEGIN
        SET @sql = N'ALTER TABLE dbo.audit_log ADD CONSTRAINT ck_audit_action_final CHECK (action IN (' + @auditActionList + N'));';
        EXEC sys.sp_executesql @sql;
    END;

    /* =================================================================
       14. TRIGGERS  (each in its own dynamic batch: CREATE OR ALTER TRIGGER
           must be the first statement of a batch)
           NOTE: no "IF ROWCOUNT_BIG() = 0" guard after SET NOCOUNT ON - SET
           resets the row count, which made such guards always return early.
       ================================================================= */

    /* 14.1 tasks.updated_at (original behaviour) */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_tasks_after_update
ON dbo.tasks
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF TRIGGER_NESTLEVEL(@@PROCID, ''AFTER'', ''DML'') > 1 RETURN;

    UPDATE t
    SET updated_at = SYSDATETIME()
    FROM dbo.tasks t
    JOIN inserted i ON i.id = t.id;
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.2 tasks: course vs legacy anchor / assigned sections */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_tasks_course_section_consistency
ON dbo.tasks
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.sections s ON s.id = i.section_id
               WHERE i.course_id <> s.course_id)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52002, N''Task course_id does not match legacy section course_id.'', 1;
    END;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.task_sections ts ON ts.task_id = i.id
               JOIN dbo.sections s ON s.id = ts.section_id
               WHERE s.course_id <> i.course_id)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52001, N''Task course_id does not match one or more assigned task_sections.'', 1;
    END;
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.3 task_sections: every assigned section must belong to the task course */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_task_sections_course_consistency
ON dbo.task_sections
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.tasks t    ON t.id = i.task_id
               JOIN dbo.sections s ON s.id = i.section_id
               WHERE t.course_id <> s.course_id)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52003, N''Task-section mapping course mismatch: the section does not belong to the task course.'', 1;
    END;
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.4 enrollments: course must match section course when section is set */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_enrollments_course_section_consistency
ON dbo.enrollments
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.sections s ON s.id = i.section_id
               WHERE i.section_id IS NOT NULL
                 AND (i.course_id IS NULL OR i.course_id <> s.course_id))
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52005, N''Enrollment course_id does not match section.course_id.'', 1;
    END;
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.5 sections: NULL-safe, multi-row-safe course change protection */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_sections_course_change_protection
ON dbo.sections
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF NOT UPDATE(course_id) RETURN;

    DECLARE @chg TABLE (id INT NOT NULL PRIMARY KEY);

    INSERT INTO @chg (id)
    SELECT i.id
    FROM inserted i
    JOIN deleted d ON d.id = i.id
    WHERE i.course_id <> d.course_id
       OR (i.course_id IS NULL     AND d.course_id IS NOT NULL)
       OR (i.course_id IS NOT NULL AND d.course_id IS NULL);

    IF NOT EXISTS (SELECT 1 FROM @chg) RETURN;

    IF EXISTS (SELECT 1 FROM dbo.enrollments e JOIN @chg c ON c.id = e.section_id)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52006, N''Section course_id cannot change while enrollments exist.'', 1;
    END;

    IF EXISTS (SELECT 1 FROM dbo.task_sections ts JOIN @chg c ON c.id = ts.section_id)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52007, N''Section course_id cannot change while task-section mappings exist.'', 1;
    END;

    IF EXISTS (SELECT 1 FROM dbo.tasks t JOIN @chg c ON c.id = t.section_id)
    BEGIN
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW 52008, N''Section course_id cannot change while legacy task anchors exist.'', 1;
    END;
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.6 submissions INSERT - original checks (50001, 50002) with ROLLBACK + THROW,
            enrollment check now uses task_sections + enrollments(course_id) */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_submissions_after_insert
ON dbo.submissions
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.tasks t ON t.id = i.task_id
               WHERE SYSDATETIME() > t.deadline)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50001, N''Deadline passed: submission rejected'', 1;
    END

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.tasks t ON t.id = i.task_id
               WHERE NOT EXISTS (SELECT 1
                                 FROM dbo.task_sections ts
                                 JOIN dbo.enrollments e
                                   ON e.section_id = ts.section_id
                                  AND e.course_id  = t.course_id
                                 WHERE ts.task_id   = t.id
                                   AND e.student_id = i.student_id))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50002, N''Student is not enrolled in this task section'', 1;
    END
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.7 submissions UPDATE - original behaviour: deadline guard on replacement (50003)
            and submitted_at refresh. Guard/refresh apply to file changes or re-pointing
            task/student; unrelated updates (e.g. comment) are not blocked. */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_submissions_after_update
ON dbo.submissions
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF TRIGGER_NESTLEVEL(@@PROCID, ''AFTER'', ''DML'') > 1 RETURN;

    DECLARE @chg TABLE (id INT NOT NULL PRIMARY KEY, key_changed BIT NOT NULL);

    INSERT INTO @chg (id, key_changed)
    SELECT i.id,
           CASE WHEN i.task_id <> d.task_id OR i.student_id <> d.student_id THEN 1 ELSE 0 END
    FROM inserted i
    JOIN deleted d ON d.id = i.id
    WHERE EXISTS (SELECT i.task_id, i.student_id, i.file_name, i.file_path, i.size_bytes
                  EXCEPT
                  SELECT d.task_id, d.student_id, d.file_name, d.file_path, d.size_bytes);

    IF NOT EXISTS (SELECT 1 FROM @chg) RETURN;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN @chg c ON c.id = i.id
               JOIN dbo.tasks t ON t.id = i.task_id
               WHERE SYSDATETIME() > t.deadline)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50003, N''Deadline passed: replacement rejected'', 1;
    END

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN @chg c ON c.id = i.id AND c.key_changed = 1
               JOIN dbo.tasks t ON t.id = i.task_id
               WHERE NOT EXISTS (SELECT 1
                                 FROM dbo.task_sections ts
                                 JOIN dbo.enrollments e
                                   ON e.section_id = ts.section_id
                                  AND e.course_id  = t.course_id
                                 WHERE ts.task_id   = t.id
                                   AND e.student_id = i.student_id))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50002, N''Student is not enrolled in this task section'', 1;
    END

    UPDATE s
    SET submitted_at = SYSDATETIME()
    FROM dbo.submissions s
    JOIN @chg c ON c.id = s.id;
END;';
    EXEC sys.sp_executesql @sql;

    /* 14.8 submission_files: the multi-file store must obey the same deadline rule.
            Cascade deletes (parent submission gone) are not blocked. Created AFTER the
            legacy backfill so migrating past-deadline submissions is not rejected. */
    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.trg_submission_files_after_change
ON dbo.submission_files
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;

    DECLARE @aff TABLE (submission_id INT NOT NULL PRIMARY KEY);

    INSERT INTO @aff (submission_id)
    SELECT submission_id FROM inserted
    UNION
    SELECT submission_id FROM deleted;

    IF EXISTS (SELECT 1
               FROM @aff a
               JOIN dbo.submissions s ON s.id = a.submission_id
               JOIN dbo.tasks t       ON t.id = s.task_id
               WHERE SYSDATETIME() > t.deadline)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50003, N''Deadline passed: replacement rejected'', 1;
    END

    UPDATE s
    SET submitted_at = SYSDATETIME()
    FROM dbo.submissions s
    JOIN @aff a ON a.submission_id = s.id;
END;';
    EXEC sys.sp_executesql @sql;

    /* =================================================================
       15. VIEWS (same names and column lists as the original;
           now driven by task_sections + enrollments.course_id.
           Student-facing views hide draft tasks; legacy rows default to published.)
       ================================================================= */

    SET @sql = N'
CREATE OR ALTER VIEW dbo.v_student_tasks
AS
SELECT  e.student_id,
        t.id        AS task_id,
        c.code      AS course_code,
        c.name      AS course_name,
        s.name      AS section_name,
        t.title,
        t.deadline,
        CASE
            WHEN sub.id IS NOT NULL THEN ''submitted''
            WHEN SYSDATETIME() > t.deadline THEN ''closed''
            ELSE ''open''
        END AS status
FROM dbo.enrollments e
JOIN dbo.sections s       ON s.id = e.section_id
JOIN dbo.courses  c       ON c.id = e.course_id
JOIN dbo.task_sections ts ON ts.section_id = s.id
JOIN dbo.tasks    t       ON t.id = ts.task_id
                         AND t.course_id = c.id
                         AND t.[status] = ''published''
LEFT JOIN dbo.submissions sub ON sub.task_id = t.id AND sub.student_id = e.student_id;';
    EXEC sys.sp_executesql @sql;

    SET @sql = N'
CREATE OR ALTER VIEW dbo.v_task_submission_status
AS
SELECT  t.id AS task_id,
        t.title,
        u.id AS student_id,
        u.name AS student_name,
        u.username,
        sub.submitted_at,
        CASE WHEN sub.id IS NULL THEN ''not submitted'' ELSE ''submitted'' END AS status
FROM dbo.tasks t
JOIN dbo.task_sections ts ON ts.task_id = t.id
JOIN dbo.enrollments e    ON e.section_id = ts.section_id
                         AND e.course_id = t.course_id
JOIN dbo.users u          ON u.id = e.student_id
LEFT JOIN dbo.submissions sub ON sub.task_id = t.id AND sub.student_id = u.id;';
    EXEC sys.sp_executesql @sql;

    SET @sql = N'
CREATE OR ALTER VIEW dbo.v_pending_reminders
AS
SELECT  e.student_id, t.id AS task_id, t.title, t.deadline
FROM dbo.tasks t
JOIN dbo.task_sections ts ON ts.task_id = t.id
JOIN dbo.enrollments e    ON e.section_id = ts.section_id
                         AND e.course_id = t.course_id
LEFT JOIN dbo.submissions sub ON sub.task_id = t.id AND sub.student_id = e.student_id
WHERE sub.id IS NULL
  AND t.[status] = ''published''
  AND t.deadline >  SYSDATETIME()
  AND t.deadline <= DATEADD(HOUR, 24, SYSDATETIME());';
    EXEC sys.sp_executesql @sql;

    SET @sql = N'
CREATE OR ALTER VIEW dbo.v_admin_overview
AS
SELECT  c.code,
        c.name AS course_name,
        s.name AS section_name,
        (SELECT COUNT(*) FROM dbo.enrollments e
          WHERE e.section_id = s.id AND e.course_id = c.id) AS students,
        (SELECT COUNT(DISTINCT t.id)
           FROM dbo.tasks t
           JOIN dbo.task_sections ts ON ts.task_id = t.id
          WHERE ts.section_id = s.id
            AND t.course_id = c.id
            AND t.deadline > SYSDATETIME()) AS active_tasks
FROM dbo.courses c
JOIN dbo.sections s ON s.course_id = c.id;';
    EXEC sys.sp_executesql @sql;

    /* =================================================================
       16. FINAL IN-TRANSACTION INTEGRITY VALIDATION
       ================================================================= */

    SET @sql = N'
IF EXISTS (SELECT 1 FROM dbo.enrollments e
           LEFT JOIN dbo.sections s ON s.id = e.section_id
           WHERE e.course_id IS NULL
              OR (e.section_id IS NOT NULL AND (s.id IS NULL OR e.course_id <> s.course_id)))
BEGIN
    SELECT e.id, e.student_id, e.section_id, e.course_id, s.course_id AS section_course_id
    FROM dbo.enrollments e LEFT JOIN dbo.sections s ON s.id = e.section_id
    WHERE e.course_id IS NULL
       OR (e.section_id IS NOT NULL AND (s.id IS NULL OR e.course_id <> s.course_id));
    THROW 53001, N''Final enrollment integrity validation failed.'', 1;
END;

IF EXISTS (SELECT 1 FROM dbo.tasks t
           LEFT JOIN dbo.sections s ON s.id = t.section_id
           WHERE t.course_id IS NULL
              OR (t.section_id IS NOT NULL AND (s.id IS NULL OR t.course_id <> s.course_id)))
BEGIN
    SELECT t.id, t.course_id, t.section_id, s.course_id AS section_course_id
    FROM dbo.tasks t LEFT JOIN dbo.sections s ON s.id = t.section_id
    WHERE t.course_id IS NULL
       OR (t.section_id IS NOT NULL AND (s.id IS NULL OR t.course_id <> s.course_id));
    THROW 53002, N''Final task course/section integrity validation failed.'', 1;
END;

IF EXISTS (SELECT 1 FROM dbo.task_sections ts
           JOIN dbo.tasks t ON t.id = ts.task_id
           JOIN dbo.sections s ON s.id = ts.section_id
           WHERE t.course_id <> s.course_id)
BEGIN
    SELECT ts.task_id, ts.section_id, t.course_id AS task_course_id, s.course_id AS section_course_id
    FROM dbo.task_sections ts
    JOIN dbo.tasks t ON t.id = ts.task_id
    JOIN dbo.sections s ON s.id = ts.section_id
    WHERE t.course_id <> s.course_id;
    THROW 53003, N''Final task_sections course integrity validation failed.'', 1;
END;

IF EXISTS (SELECT 1 FROM dbo.submissions sub
           JOIN dbo.tasks t ON t.id = sub.task_id
           WHERE NOT EXISTS (SELECT 1
                             FROM dbo.task_sections ts
                             JOIN dbo.enrollments e ON e.section_id = ts.section_id AND e.course_id = t.course_id
                             WHERE ts.task_id = t.id AND e.student_id = sub.student_id))
BEGIN
    SELECT sub.id AS submission_id, sub.task_id, sub.student_id, sub.file_name, sub.file_path
    FROM dbo.submissions sub
    JOIN dbo.tasks t ON t.id = sub.task_id
    WHERE NOT EXISTS (SELECT 1
                      FROM dbo.task_sections ts
                      JOIN dbo.enrollments e ON e.section_id = ts.section_id AND e.course_id = t.course_id
                      WHERE ts.task_id = t.id AND e.student_id = sub.student_id);
    THROW 53006, N''Existing submission is not associated with an enrollment in a section assigned to its task. Fix or review the rows above.'', 1;
END;';
    EXEC sys.sp_executesql @sql;

    IF @sfMarkerAbsent = 1
       AND EXISTS (SELECT 1 FROM dbo.submissions s
                   WHERE NOT EXISTS (SELECT 1 FROM dbo.submission_files sf WHERE sf.submission_id = s.id))
    BEGIN
        SELECT s.id AS submission_id, s.file_name, s.file_path
        FROM dbo.submissions s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.submission_files sf WHERE sf.submission_id = s.id);
        THROW 53005, N'One or more submissions have no submission_files row after migration.', 1;
    END;

    IF EXISTS (SELECT 1 FROM sys.indexes
               WHERE is_unique = 0
                 AND ((object_id = OBJECT_ID(N'dbo.users') AND name IN (N'ux_users_email', N'ux_users_student_id', N'ux_users_staff_id'))
                   OR (object_id = OBJECT_ID(N'dbo.enrollments') AND name = N'ux_enrollments_student_course')))
    BEGIN
        THROW 53007, N'An index with a required unique-index name exists but is not UNIQUE. Resolve manually.', 1;
    END;

    /* =================================================================
       17. COMMIT
       ================================================================= */

    COMMIT TRANSACTION;

    IF OBJECT_ID(N'tempdb..#req_cols') IS NOT NULL DROP TABLE #req_cols;
    IF OBJECT_ID(N'tempdb..#valchk')   IS NOT NULL DROP TABLE #valchk;

    PRINT N'AttendWise migration completed successfully.';

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF OBJECT_ID(N'tempdb..#req_cols') IS NOT NULL DROP TABLE #req_cols;
    IF OBJECT_ID(N'tempdb..#valchk')   IS NOT NULL DROP TABLE #valchk;

    PRINT N'AttendWise migration FAILED and was rolled back. No changes were kept.';

    THROW;

END CATCH;
GO
