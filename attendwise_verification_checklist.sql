/* =====================================================================
   AttendWise - VERIFICATION CHECKLIST (read-only SELECTs)
   Run on the disposable copy AFTER the migration. Each query is labelled;
   "expect" says what a healthy result looks like.
   ===================================================================== */
USE attendwise;
GO

/* ---- 0. SNAPSHOT BEFORE MIGRATION (run once, BEFORE the migration) ----
   Keep these numbers to prove nothing was lost. */
SELECT 'users' t, COUNT(*) n FROM dbo.users UNION ALL
SELECT 'courses', COUNT(*) FROM dbo.courses UNION ALL
SELECT 'sections', COUNT(*) FROM dbo.sections UNION ALL
SELECT 'section_staff', COUNT(*) FROM dbo.section_staff UNION ALL
SELECT 'enrollments', COUNT(*) FROM dbo.enrollments UNION ALL
SELECT 'tasks', COUNT(*) FROM dbo.tasks UNION ALL
SELECT 'task_attachments', COUNT(*) FROM dbo.task_attachments UNION ALL
SELECT 'submissions', COUNT(*) FROM dbo.submissions UNION ALL
SELECT 'notifications', COUNT(*) FROM dbo.notifications UNION ALL
SELECT 'audit_log', COUNT(*) FROM dbo.audit_log UNION ALL
SELECT 'password_resets', COUNT(*) FROM dbo.password_resets;
GO

/* ---- 1. REQUIRED TABLES  (expect: 19 rows, present = 1) ---- */
SELECT v.name AS required_table, CASE WHEN OBJECT_ID(N'dbo.' + v.name, N'U') IS NULL THEN 0 ELSE 1 END AS present
FROM (VALUES (N'users'),(N'departments'),(N'academic_years'),(N'courses'),(N'course_departments'),
             (N'course_academic_years'),(N'sections'),(N'section_staff'),(N'enrollments'),(N'tasks'),
             (N'task_sections'),(N'task_attachments'),(N'submissions'),(N'submission_files'),
             (N'notifications'),(N'support_tickets'),(N'support_ticket_replies'),(N'password_resets'),
             (N'audit_log')) v(name)
ORDER BY present, v.name;

/* ---- 2. REQUIRED COLUMNS (expect: 0 rows = nothing missing) ---- */
SELECT r.t AS table_name, r.c AS missing_column
FROM (VALUES
 (N'users',N'email'),(N'users',N'phone'),(N'users',N'student_id'),(N'users',N'staff_id'),
 (N'users',N'department_id'),(N'users',N'academic_year_id'),(N'users',N'must_change_password'),
 (N'users',N'settings_new_submissions'),(N'users',N'settings_deadline_alerts'),
 (N'courses',N'doctor_id'),
 (N'enrollments',N'course_id'),(N'enrollments',N'created_at'),
 (N'tasks',N'course_id'),(N'tasks',N'type'),(N'tasks',N'status'),(N'tasks',N'reminder'),
 (N'submissions',N'comment'),(N'submissions',N'size_bytes'),
 (N'notifications',N'title'),(N'notifications',N'sub'),(N'notifications',N'support_ticket_id'),
 (N'submission_files',N'original_name'),(N'submission_files',N'stored_name'),(N'submission_files',N'file_path'),
 (N'submission_files',N'mime_type'),(N'submission_files',N'size_bytes'),(N'submission_files',N'created_at'),
 (N'task_sections',N'task_id'),(N'task_sections',N'section_id')
) r(t,c)
WHERE COL_LENGTH(N'dbo.' + r.t, r.c) IS NULL;

/* NOT NULL requirements (expect: is_nullable = 0 for all 3 rows) */
SELECT OBJECT_NAME(c.object_id) AS table_name, c.name AS column_name, c.is_nullable
FROM sys.columns c
WHERE (c.object_id = OBJECT_ID(N'dbo.tasks')       AND c.name = N'course_id')
   OR (c.object_id = OBJECT_ID(N'dbo.enrollments') AND c.name = N'course_id')
   OR (c.object_id = OBJECT_ID(N'dbo.tasks')       AND c.name = N'section_id');

/* ---- 3. FOREIGN KEYS with delete action (expect: actions exactly as listed in the script header) ---- */
SELECT OBJECT_NAME(fk.parent_object_id) AS child_table,
       fk.name AS fk_name,
       OBJECT_NAME(fk.referenced_object_id) AS parent_table,
       fk.delete_referential_action_desc AS on_delete,
       fk.is_disabled, fk.is_not_trusted
FROM sys.foreign_keys fk
ORDER BY child_table, fk_name;

/* untrusted / disabled FKs (expect: 0 rows) */
SELECT OBJECT_NAME(parent_object_id) AS tbl, name FROM sys.foreign_keys WHERE is_disabled = 1 OR is_not_trusted = 1;

/* orphan check on new FKs (expect: all 0) */
SELECT 'task_sections->tasks' chk, COUNT(*) n FROM dbo.task_sections ts LEFT JOIN dbo.tasks t ON t.id = ts.task_id WHERE t.id IS NULL
UNION ALL SELECT 'task_sections->sections', COUNT(*) FROM dbo.task_sections ts LEFT JOIN dbo.sections s ON s.id = ts.section_id WHERE s.id IS NULL
UNION ALL SELECT 'submission_files->submissions', COUNT(*) FROM dbo.submission_files f LEFT JOIN dbo.submissions s ON s.id = f.submission_id WHERE s.id IS NULL
UNION ALL SELECT 'tasks->courses', COUNT(*) FROM dbo.tasks t LEFT JOIN dbo.courses c ON c.id = t.course_id WHERE c.id IS NULL
UNION ALL SELECT 'enrollments->courses', COUNT(*) FROM dbo.enrollments e LEFT JOIN dbo.courses c ON c.id = e.course_id WHERE c.id IS NULL;

/* ---- 4. UNIQUE INDEXES (expect: 4 rows, is_unique = 1) ---- */
SELECT OBJECT_NAME(i.object_id) AS tbl, i.name, i.is_unique, i.has_filter, i.filter_definition
FROM sys.indexes i
WHERE i.name IN (N'ux_users_email', N'ux_users_student_id', N'ux_users_staff_id', N'ux_enrollments_student_course');

/* duplicates that would break them (expect: 0 rows each) */
SELECT email, COUNT(*) n FROM dbo.users WHERE email IS NOT NULL GROUP BY email HAVING COUNT(*) > 1;
SELECT student_id, COUNT(*) n FROM dbo.users WHERE student_id IS NOT NULL GROUP BY student_id HAVING COUNT(*) > 1;
SELECT staff_id, COUNT(*) n FROM dbo.users WHERE staff_id IS NOT NULL GROUP BY staff_id HAVING COUNT(*) > 1;
SELECT student_id, course_id, COUNT(*) n FROM dbo.enrollments GROUP BY student_id, course_id HAVING COUNT(*) > 1;

/* ---- 5. CHECK CONSTRAINTS (expect: ck_tasks_type/status/reminder, ck_notif_type_final,
         ck_audit_action_final present; ck_notif_type and ck_audit_action ABSENT; none untrusted) ---- */
SELECT OBJECT_NAME(parent_object_id) AS tbl, name, is_disabled, is_not_trusted, definition
FROM sys.check_constraints
WHERE name IN (N'ck_tasks_type', N'ck_tasks_status', N'ck_tasks_reminder',
               N'ck_notif_type', N'ck_notif_type_final', N'ck_audit_action', N'ck_audit_action_final',
               N'ck_users_role', N'ck_support_tickets_status')
ORDER BY tbl, name;

/* ---- 6. TRIGGERS (expect: 11 rows incl. the 8 below, is_disabled = 0) ---- */
SELECT OBJECT_NAME(parent_id) AS tbl, name, is_disabled, is_instead_of_trigger
FROM sys.triggers
WHERE name IN (N'trg_tasks_after_update', N'trg_tasks_course_section_consistency',
               N'trg_task_sections_course_consistency', N'trg_enrollments_course_section_consistency',
               N'trg_sections_course_change_protection', N'trg_submissions_after_insert',
               N'trg_submissions_after_update', N'trg_submission_files_after_change')
ORDER BY tbl, name;

/* ---- 7. VIEWS (expect: 4 rows; each SELECT TOP 0 must succeed) ---- */
SELECT name FROM sys.views WHERE name IN (N'v_student_tasks', N'v_task_submission_status', N'v_pending_reminders', N'v_admin_overview');
SELECT TOP 0 * FROM dbo.v_student_tasks;
SELECT TOP 0 * FROM dbo.v_task_submission_status;
SELECT TOP 0 * FROM dbo.v_pending_reminders;
SELECT TOP 0 * FROM dbo.v_admin_overview;

/* ---- 8. ENROLLMENT / COURSE CONSISTENCY (expect: 0 rows) ---- */
SELECT e.id, e.student_id, e.section_id, e.course_id, s.course_id AS section_course_id
FROM dbo.enrollments e JOIN dbo.sections s ON s.id = e.section_id
WHERE e.course_id <> s.course_id;

/* ---- 9. TASK / SECTION CONSISTENCY (expect: 0 rows each) ---- */
SELECT t.id, t.course_id, t.section_id, s.course_id AS anchor_course_id           -- legacy anchor vs course
FROM dbo.tasks t JOIN dbo.sections s ON s.id = t.section_id WHERE t.course_id <> s.course_id;

SELECT ts.task_id, ts.section_id, t.course_id, s.course_id AS section_course_id    -- mapping vs course
FROM dbo.task_sections ts JOIN dbo.tasks t ON t.id = ts.task_id JOIN dbo.sections s ON s.id = ts.section_id
WHERE t.course_id <> s.course_id;

SELECT t.id AS task_without_any_section, t.status                                  -- informational: published tasks need >= 1 mapping
FROM dbo.tasks t WHERE NOT EXISTS (SELECT 1 FROM dbo.task_sections ts WHERE ts.task_id = t.id);

SELECT t.id AS anchor_not_in_task_sections, t.section_id                           -- informational on migrated legacy data
FROM dbo.tasks t WHERE NOT EXISTS (SELECT 1 FROM dbo.task_sections ts WHERE ts.task_id = t.id AND ts.section_id = t.section_id);

/* ---- 10. SUBMISSION / FILE MIGRATION COUNTS ---- */
/* expect: submissions_without_file = 0 ; legacy_files_missing = 0 (every legacy name+path is present) */
SELECT (SELECT COUNT(*) FROM dbo.submissions) AS submissions,
       (SELECT COUNT(*) FROM dbo.submission_files) AS submission_files,
       (SELECT COUNT(*) FROM dbo.submissions s WHERE NOT EXISTS (SELECT 1 FROM dbo.submission_files f WHERE f.submission_id = s.id)) AS submissions_without_file,
       (SELECT COUNT(*) FROM dbo.submissions s WHERE NOT EXISTS (SELECT 1 FROM dbo.submission_files f
              WHERE f.submission_id = s.id AND f.original_name = s.file_name AND f.file_path = s.file_path)) AS legacy_files_missing;

/* expect: 0 rows (no duplicated migrated legacy file) */
SELECT submission_id, original_name, file_path, COUNT(*) n
FROM dbo.submission_files GROUP BY submission_id, original_name, file_path HAVING COUNT(*) > 1;

/* markers proving the backfills ran exactly once (expect: 2 rows) */
SELECT OBJECT_NAME(major_id) AS tbl, name, value
FROM sys.extended_properties
WHERE class = 1 AND minor_id = 0 AND name LIKE N'attendwise_migration_%';

/* every existing submission still has a valid student + task + enrollment (expect: 0 rows) */
SELECT sub.id
FROM dbo.submissions sub
JOIN dbo.tasks t ON t.id = sub.task_id
WHERE NOT EXISTS (SELECT 1 FROM dbo.task_sections ts
                  JOIN dbo.enrollments e ON e.section_id = ts.section_id AND e.course_id = t.course_id
                  WHERE ts.task_id = t.id AND e.student_id = sub.student_id);

/* ---- 11. EXISTING DATA PRESERVATION
        Re-run the section 0 snapshot: every legacy count must be >= its pre-migration value
        (equal on a quiet copy). Also: updated_at was not touched by the backfill. ---- */
/* BEFORE migrating, save:  SELECT id, updated_at, title, deadline INTO dbo.zz_tasks_snapshot FROM dbo.tasks;
   (create it on the disposable copy only; drop it afterwards). AFTER migrating, expect 0 rows: */
-- SELECT t.id FROM dbo.tasks t JOIN dbo.zz_tasks_snapshot z ON z.id = t.id
-- WHERE t.updated_at <> z.updated_at OR t.title <> z.title OR t.deadline <> z.deadline;
/* Same idea for submissions: snapshot (id, file_name, file_path, submitted_at) and compare. */

/* ---- 12. FUNCTIONAL SMOKE TESTS (run inside a transaction on the DISPOSABLE copy, then ROLLBACK) ----
   a) late insert is rejected with error 50001:
        BEGIN TRAN; INSERT dbo.submissions(task_id, student_id, file_name, file_path)
        SELECT TOP 1 t.id, e.student_id, N'x', N'x' FROM dbo.tasks t
        JOIN dbo.task_sections ts ON ts.task_id = t.id JOIN dbo.enrollments e ON e.section_id = ts.section_id
        WHERE t.deadline < SYSDATETIME();   -- expect Msg 50001, transaction rolled back
   b) section course change with enrollments is rejected with 52006:
        UPDATE dbo.sections SET course_id = (SELECT TOP 1 id FROM dbo.courses WHERE id <> sections.course_id)
        WHERE id IN (SELECT section_id FROM dbo.enrollments);   -- expect Msg 52006
   c) task_sections row in a different course is rejected with 52003.
   d) replacing a file after the deadline is rejected with 50003; updating only submissions.comment is NOT.
*/
