using AttendWise.API.Models;
using Microsoft.EntityFrameworkCore;
using System.Reflection.Emit;

namespace AttendWise.API.Data;

public class AttendWiseDbContext : DbContext
{
    public AttendWiseDbContext(DbContextOptions<AttendWiseDbContext> options) : base(options) { }

    public DbSet<User> Users => Set<User>();
    public DbSet<PasswordReset> PasswordResets => Set<PasswordReset>();
    public DbSet<Course> Courses => Set<Course>();
    public DbSet<Section> Sections => Set<Section>();
    public DbSet<SectionStaff> SectionStaff => Set<SectionStaff>();
    public DbSet<Enrollment> Enrollments => Set<Enrollment>();
    public DbSet<TaskItem> Tasks => Set<TaskItem>();
    public DbSet<TaskAttachment> TaskAttachments => Set<TaskAttachment>();
    public DbSet<Submission> Submissions => Set<Submission>();
    public DbSet<Notification> Notifications => Set<Notification>();
    public DbSet<AuditLog> AuditLogs => Set<AuditLog>();

    // Views
    public DbSet<StudentTaskView> StudentTasksView => Set<StudentTaskView>();
    public DbSet<TaskSubmissionStatusView> TaskSubmissionStatusView => Set<TaskSubmissionStatusView>();
    public DbSet<PendingReminderView> PendingRemindersView => Set<PendingReminderView>();
    public DbSet<AdminOverviewView> AdminOverviewView => Set<AdminOverviewView>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        // تعريف الـ Triggers عشان EF Core يتعامل معاها صح
        modelBuilder.Entity<TaskItem>()
            .ToTable("tasks", tb => tb.HasTrigger("trg_tasks_after_update"));

        modelBuilder.Entity<Submission>()
            .ToTable("submissions", tb =>
            {
                tb.HasTrigger("trg_submissions_after_insert");
                tb.HasTrigger("trg_submissions_after_update");
            });

        // ربط الـ Views (بدون Primary Key)
        modelBuilder.Entity<StudentTaskView>().HasNoKey().ToView("v_student_tasks");
        modelBuilder.Entity<TaskSubmissionStatusView>().HasNoKey().ToView("v_task_submission_status");
        modelBuilder.Entity<PendingReminderView>().HasNoKey().ToView("v_pending_reminders");
        modelBuilder.Entity<AdminOverviewView>().HasNoKey().ToView("v_admin_overview");

        // قيم افتراضية من السيرفر
        modelBuilder.Entity<User>().Property(u => u.CreatedAt).HasDefaultValueSql("SYSDATETIME()");
        modelBuilder.Entity<TaskItem>().Property(t => t.CreatedAt).HasDefaultValueSql("SYSDATETIME()");
        modelBuilder.Entity<TaskItem>().Property(t => t.UpdatedAt).HasDefaultValueSql("SYSDATETIME()");
        modelBuilder.Entity<TaskAttachment>().Property(a => a.UploadedAt).HasDefaultValueSql("SYSDATETIME()");
        modelBuilder.Entity<Submission>().Property(s => s.SubmittedAt).HasDefaultValueSql("SYSDATETIME()");
        modelBuilder.Entity<Notification>().Property(n => n.CreatedAt).HasDefaultValueSql("SYSDATETIME()");
        modelBuilder.Entity<AuditLog>().Property(a => a.CreatedAt).HasDefaultValueSql("SYSDATETIME()");
    }
}