using System.ComponentModel.DataAnnotations.Schema;

namespace AttendWise.API.Models;

public class StudentTaskView
{
    [Column("student_id")] public int StudentId { get; set; }
    [Column("task_id")] public int TaskId { get; set; }
    [Column("course_code")] public string CourseCode { get; set; } = string.Empty;
    [Column("course_name")] public string CourseName { get; set; } = string.Empty;
    [Column("section_name")] public string SectionName { get; set; } = string.Empty;
    [Column("title")] public string Title { get; set; } = string.Empty;
    [Column("deadline")] public DateTime Deadline { get; set; }
    [Column("status")] public string Status { get; set; } = string.Empty; // open, submitted, closed
}

public class TaskSubmissionStatusView
{
    [Column("task_id")] public int TaskId { get; set; }
    [Column("title")] public string Title { get; set; } = string.Empty;
    [Column("student_id")] public int StudentId { get; set; }
    [Column("student_name")] public string StudentName { get; set; } = string.Empty;
    [Column("username")] public string Username { get; set; } = string.Empty;
    [Column("submitted_at")] public DateTime? SubmittedAt { get; set; }
    [Column("status")] public string Status { get; set; } = string.Empty; // submitted, not submitted
}

public class PendingReminderView
{
    [Column("student_id")] public int StudentId { get; set; }
    [Column("task_id")] public int TaskId { get; set; }
    [Column("title")] public string Title { get; set; } = string.Empty;
    [Column("deadline")] public DateTime Deadline { get; set; }
}

public class AdminOverviewView
{
    [Column("code")] public string Code { get; set; } = string.Empty;
    [Column("course_name")] public string CourseName { get; set; } = string.Empty;
    [Column("section_name")] public string SectionName { get; set; } = string.Empty;
    [Column("students")] public int Students { get; set; }
    [Column("active_tasks")] public int ActiveTasks { get; set; }
}