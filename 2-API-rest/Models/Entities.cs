using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace AttendWise.API.Models;

[Table("users")]
public class User
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("name")] public string Name { get; set; } = string.Empty;
    [Column("national_id")] public string NationalId { get; set; } = string.Empty;
    [Column("username")] public string Username { get; set; } = string.Empty;
    [Column("password_hash")] public string PasswordHash { get; set; } = string.Empty;
    [Column("role")] public string Role { get; set; } = "student"; // admin, doctor, ta, student
    [Column("is_active")] public bool IsActive { get; set; } = true;
    [Column("created_at")] public DateTime CreatedAt { get; set; }
}

[Table("password_resets")]
public class PasswordReset
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("user_id")] public int UserId { get; set; }
    [Column("token_hash")] public string TokenHash { get; set; } = string.Empty;
    [Column("expires_at")] public DateTime ExpiresAt { get; set; }
    [Column("used_at")] public DateTime? UsedAt { get; set; }
}

[Table("courses")]
public class Course
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("code")] public string Code { get; set; } = string.Empty;
    [Column("name")] public string Name { get; set; } = string.Empty;
    public ICollection<Section> Sections { get; set; } = new List<Section>();
}

[Table("sections")]
public class Section
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("course_id")] public int CourseId { get; set; }
    [Column("name")] public string Name { get; set; } = string.Empty;
    [ForeignKey("CourseId")] public Course? Course { get; set; }
}

[Table("section_staff")]
public class SectionStaff
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("section_id")] public int SectionId { get; set; }
    [Column("user_id")] public int UserId { get; set; }
}

[Table("enrollments")]
public class Enrollment
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("student_id")] public int StudentId { get; set; }
    [Column("section_id")] public int SectionId { get; set; }
}

[Table("tasks")]
public class TaskItem
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("section_id")] public int SectionId { get; set; }
    [Column("title")] public string Title { get; set; } = string.Empty;
    [Column("description")] public string? Description { get; set; }
    [Column("deadline")] public DateTime Deadline { get; set; }
    [Column("created_by")] public int CreatedBy { get; set; }
    [Column("created_at")] public DateTime CreatedAt { get; set; }
    [Column("updated_at")] public DateTime UpdatedAt { get; set; }
    public ICollection<TaskAttachment> Attachments { get; set; } = new List<TaskAttachment>();
}

[Table("task_attachments")]
public class TaskAttachment
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("task_id")] public int TaskId { get; set; }
    [Column("file_name")] public string FileName { get; set; } = string.Empty;
    [Column("file_path")] public string FilePath { get; set; } = string.Empty;
    [Column("uploaded_at")] public DateTime UploadedAt { get; set; }
}

[Table("submissions")]
public class Submission
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("task_id")] public int TaskId { get; set; }
    [Column("student_id")] public int StudentId { get; set; }
    [Column("file_name")] public string FileName { get; set; } = string.Empty;
    [Column("file_path")] public string FilePath { get; set; } = string.Empty;
    [Column("submitted_at")] public DateTime SubmittedAt { get; set; }
}

[Table("notifications")]
public class Notification
{
    [Key][Column("id")] public int Id { get; set; }
    [Column("user_id")] public int UserId { get; set; }
    [Column("task_id")] public int? TaskId { get; set; }
    [Column("type")] public string Type { get; set; } = string.Empty; // new_task, reminder_24h, deadline_changed
    [Column("message")] public string Message { get; set; } = string.Empty;
    [Column("is_read")] public bool IsRead { get; set; }
    [Column("created_at")] public DateTime CreatedAt { get; set; }
}

[Table("audit_log")]
public class AuditLog
{
    [Key][Column("id")] public long Id { get; set; }
    [Column("user_id")] public int? UserId { get; set; }
    [Column("action")] public string Action { get; set; } = string.Empty;
    [Column("target_type")] public string? TargetType { get; set; }
    [Column("target_id")] public int? TargetId { get; set; }
    [Column("ip_address")] public string? IpAddress { get; set; }
    [Column("created_at")] public DateTime CreatedAt { get; set; }
}