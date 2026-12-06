-- =====================================================================
-- AttendWise - Academic Task & Deadline System
-- Database schema for Microsoft SQL Server (T-SQL, 3NF), from the SRS v1.0
-- Run the whole file in SSMS (F5).
-- =====================================================================

USE master;
GO

IF DB_ID('attendwise') IS NOT NULL
BEGIN
    ALTER DATABASE attendwise SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE attendwise;
END
GO

CREATE DATABASE attendwise;
GO

USE attendwise;
GO

-- ---------------------------------------------------------------------
-- 1. USERS  (FR-01..FR-04)
-- ---------------------------------------------------------------------
CREATE TABLE users (
    id             INT IDENTITY(1,1) PRIMARY KEY,
    name           NVARCHAR(100) NOT NULL,
    national_id    CHAR(14)      NOT NULL UNIQUE,          -- private, never public
    username       NVARCHAR(50)  NOT NULL UNIQUE,
    password_hash  NVARCHAR(255) NOT NULL,                 -- hashed + salted (bcrypt/argon2)
    role           VARCHAR(10)   NOT NULL
                   CONSTRAINT ck_users_role CHECK (role IN ('admin','doctor','ta','student')),
    is_active      BIT           NOT NULL DEFAULT 1,       -- FR-03 deactivate instead of delete
    created_at     DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

CREATE TABLE password_resets (                             -- FR-04 secure reset link
    id          INT IDENTITY(1,1) PRIMARY KEY,
    user_id     INT       NOT NULL,
    token_hash  CHAR(64)  NOT NULL UNIQUE,
    expires_at  DATETIME2 NOT NULL,
    used_at     DATETIME2 NULL,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);
GO

-- ---------------------------------------------------------------------
-- 2. COURSES & SECTIONS  (FR-05..FR-08)
-- ---------------------------------------------------------------------
CREATE TABLE courses (
    id    INT IDENTITY(1,1) PRIMARY KEY,
    code  NVARCHAR(20)  NOT NULL UNIQUE,
    name  NVARCHAR(150) NOT NULL
);
GO

CREATE TABLE sections (
    id         INT IDENTITY(1,1) PRIMARY KEY,
    course_id  INT          NOT NULL,
    name       NVARCHAR(50) NOT NULL,
    UNIQUE (course_id, name),
    FOREIGN KEY (course_id) REFERENCES courses(id) ON DELETE CASCADE
);
GO

-- Doctors and TAs assigned to a section (FR-06)
CREATE TABLE section_staff (
    id          INT IDENTITY(1,1) PRIMARY KEY,
    section_id  INT NOT NULL,
    user_id     INT NOT NULL,                              -- must have role doctor/ta (checked in app)
    UNIQUE (section_id, user_id),
    FOREIGN KEY (section_id) REFERENCES sections(id) ON DELETE CASCADE,
    FOREIGN KEY (user_id)    REFERENCES users(id)    ON DELETE CASCADE
);
GO

-- Student <-> section (FR-07, filled by CSV upload)
CREATE TABLE enrollments (
    id          INT IDENTITY(1,1) PRIMARY KEY,
    student_id  INT NOT NULL,
    section_id  INT NOT NULL,
    UNIQUE (student_id, section_id),
    FOREIGN KEY (student_id) REFERENCES users(id)    ON DELETE CASCADE,
    FOREIGN KEY (section_id) REFERENCES sections(id) ON DELETE CASCADE
);
GO

-- ---------------------------------------------------------------------
-- 3. TASKS  (FR-09..FR-13)
-- ---------------------------------------------------------------------
CREATE TABLE tasks (
    id           INT IDENTITY(1,1) PRIMARY KEY,
    section_id   INT           NOT NULL,
    title        NVARCHAR(200) NOT NULL,
    description  NVARCHAR(MAX) NULL,
    deadline     DATETIME2     NOT NULL,                   -- server time is the reference
    created_by   INT           NOT NULL,                   -- doctor or TA
    created_at   DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    updated_at   DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    FOREIGN KEY (section_id) REFERENCES sections(id) ON DELETE CASCADE,
    FOREIGN KEY (created_by) REFERENCES users(id)
);
GO

CREATE INDEX idx_tasks_section_deadline ON tasks (section_id, deadline);
GO

-- Replaces MySQL's "ON UPDATE CURRENT_TIMESTAMP"
CREATE TRIGGER trg_tasks_after_update
ON tasks
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE t
    SET updated_at = SYSDATETIME()
    FROM tasks t
    JOIN inserted i ON i.id = t.id;
END;
GO

CREATE TABLE task_attachments (                            -- FR-10
    id          INT IDENTITY(1,1) PRIMARY KEY,
    task_id     INT           NOT NULL,
    file_name   NVARCHAR(255) NOT NULL,
    file_path   NVARCHAR(500) NOT NULL,
    uploaded_at DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    FOREIGN KEY (task_id) REFERENCES tasks(id) ON DELETE CASCADE
);
GO

-- ---------------------------------------------------------------------
-- 4. SUBMISSIONS  (FR-14..FR-19)
-- One row per (task, student). Replacing a file updates the row.
-- The app must overwrite file_path only AFTER the new upload succeeds (FR-16).
-- ---------------------------------------------------------------------
CREATE TABLE submissions (
    id            INT IDENTITY(1,1) PRIMARY KEY,
    task_id       INT           NOT NULL,
    student_id    INT           NOT NULL,
    file_name     NVARCHAR(255) NOT NULL,
    file_path     NVARCHAR(500) NOT NULL,
    submitted_at  DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    UNIQUE (task_id, student_id),
    FOREIGN KEY (task_id)    REFERENCES tasks(id) ON DELETE CASCADE,
    FOREIGN KEY (student_id) REFERENCES users(id) ON DELETE CASCADE
);
GO

-- ---------------------------------------------------------------------
-- 5. NOTIFICATIONS  (FR-20..FR-23)
-- ---------------------------------------------------------------------
CREATE TABLE notifications (
    id          INT IDENTITY(1,1) PRIMARY KEY,
    user_id     INT           NOT NULL,
    task_id     INT           NULL,
    type        VARCHAR(20)   NOT NULL
                CONSTRAINT ck_notif_type CHECK (type IN ('new_task','reminder_24h','deadline_changed')),
    message     NVARCHAR(500) NOT NULL,
    is_read     BIT           NOT NULL DEFAULT 0,          -- FR-23
    created_at  DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    FOREIGN KEY (task_id) REFERENCES tasks(id) ON DELETE CASCADE
);
GO

CREATE INDEX idx_notif_user_read ON notifications (user_id, is_read);
GO

-- The 24h reminder is sent only once per student per task.
-- (Other types, e.g. several "deadline_changed" notices, are not restricted.)
CREATE UNIQUE INDEX ux_notif_one_reminder
ON notifications (user_id, task_id)
WHERE type = 'reminder_24h';
GO

-- ---------------------------------------------------------------------
-- 6. AUDIT LOG  (FR-27)
-- ---------------------------------------------------------------------
CREATE TABLE audit_log (
    id          BIGINT IDENTITY(1,1) PRIMARY KEY,
    user_id     INT          NULL,
    action      VARCHAR(30)  NOT NULL
                CONSTRAINT ck_audit_action CHECK (action IN
                  ('login','login_failed','publish_task','edit_task','delete_task',
                   'upload_submission','download_submission','csv_import','csv_export')),
    target_type VARCHAR(30)  NULL,
    target_id   INT          NULL,
    ip_address  VARCHAR(45)  NULL,
    created_at  DATETIME2    NOT NULL DEFAULT SYSDATETIME(),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE SET NULL
);
GO

CREATE INDEX idx_audit_user    ON audit_log (user_id);
CREATE INDEX idx_audit_created ON audit_log (created_at);
GO

-- ---------------------------------------------------------------------
-- 7. DEADLINE ENFORCEMENT AT DB LEVEL (FR-17, FR-18: no late submissions)
-- Server time (SYSDATETIME) is the reference.
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_submissions_after_insert
ON submissions
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN tasks t ON t.id = i.task_id
               WHERE SYSDATETIME() > t.deadline)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50001, 'Deadline passed: submission rejected', 1;
    END

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN tasks t ON t.id = i.task_id
               WHERE NOT EXISTS (SELECT 1 FROM enrollments e
                                 WHERE e.section_id = t.section_id
                                   AND e.student_id = i.student_id))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50002, 'Student is not enrolled in this task section', 1;
    END
END;
GO

CREATE TRIGGER trg_submissions_after_update
ON submissions
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN tasks t ON t.id = i.task_id
               WHERE SYSDATETIME() > t.deadline)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50003, 'Deadline passed: replacement rejected', 1;
    END

    UPDATE s
    SET submitted_at = SYSDATETIME()
    FROM submissions s
    JOIN inserted i ON i.id = s.id;
END;
GO

-- ---------------------------------------------------------------------
-- 8. VIEWS
-- ---------------------------------------------------------------------

-- FR-13: student task list with status (open / submitted / closed)
CREATE VIEW v_student_tasks AS
SELECT  e.student_id,
        t.id        AS task_id,
        c.code      AS course_code,
        c.name      AS course_name,
        s.name      AS section_name,
        t.title,
        t.deadline,
        CASE
            WHEN sub.id IS NOT NULL THEN 'submitted'
            WHEN SYSDATETIME() > t.deadline THEN 'closed'
            ELSE 'open'
        END AS status
FROM enrollments e
JOIN sections s ON s.id = e.section_id
JOIN courses  c ON c.id = s.course_id
JOIN tasks    t ON t.section_id = s.id
LEFT JOIN submissions sub ON sub.task_id = t.id AND sub.student_id = e.student_id;
GO

-- FR-24 / FR-25: per task, who submitted and who didn't
CREATE VIEW v_task_submission_status AS
SELECT  t.id AS task_id,
        t.title,
        u.id AS student_id,
        u.name AS student_name,
        u.username,
        sub.submitted_at,
        CASE WHEN sub.id IS NULL THEN 'not submitted' ELSE 'submitted' END AS status
FROM tasks t
JOIN enrollments e ON e.section_id = t.section_id
JOIN users u       ON u.id = e.student_id
LEFT JOIN submissions sub ON sub.task_id = t.id AND sub.student_id = u.id;
GO

-- FR-21: students who need a reminder (deadline within 24h, not submitted)
CREATE VIEW v_pending_reminders AS
SELECT  e.student_id, t.id AS task_id, t.title, t.deadline
FROM tasks t
JOIN enrollments e ON e.section_id = t.section_id
LEFT JOIN submissions sub ON sub.task_id = t.id AND sub.student_id = e.student_id
WHERE sub.id IS NULL
  AND t.deadline >  SYSDATETIME()
  AND t.deadline <= DATEADD(HOUR, 24, SYSDATETIME());
GO

-- FR-26: admin overview
CREATE VIEW v_admin_overview AS
SELECT  c.code,
        c.name AS course_name,
        s.name AS section_name,
        (SELECT COUNT(*) FROM enrollments e WHERE e.section_id = s.id) AS students,
        (SELECT COUNT(*) FROM tasks t
          WHERE t.section_id = s.id AND t.deadline > SYSDATETIME()) AS active_tasks
FROM courses c
JOIN sections s ON s.course_id = c.id;
GO

-- ---------------------------------------------------------------------
-- 9. SAMPLE DATA (for testing only; replace password hashes in real use)
-- ---------------------------------------------------------------------
INSERT INTO users (name, national_id, username, password_hash, role) VALUES
 (N'System Admin', '29001010000001', N'admin',    N'CHANGE_ME_HASH', 'admin'),
 (N'Dr. Ahmed',    '27001010000002', N'dr.ahmed', N'CHANGE_ME_HASH', 'doctor'),
 (N'TA Sara',      '29501010000003', N'ta.sara',  N'CHANGE_ME_HASH', 'ta'),
 (N'Student One',  '30501010000004', N'student1', N'CHANGE_ME_HASH', 'student'),
 (N'Student Two',  '30501010000005', N'student2', N'CHANGE_ME_HASH', 'student');

INSERT INTO courses (code, name) VALUES (N'CS301', N'Systems Analysis and Design');
INSERT INTO sections (course_id, name) VALUES (1, N'Section A');
INSERT INTO section_staff (section_id, user_id) VALUES (1, 2), (1, 3);
INSERT INTO enrollments (student_id, section_id) VALUES (4, 1), (5, 1);
INSERT INTO tasks (section_id, title, description, deadline, created_by)
VALUES (1, N'Assignment 1', N'Draw the use case diagram', DATEADD(DAY, 7, SYSDATETIME()), 2);
GO
