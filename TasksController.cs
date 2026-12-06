using System.Security.Claims;
using AttendWise.API.Data;
using AttendWise.API.DTOs;
using AttendWise.API.Models;
using AttendWise.API.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendWise.API.Controllers;

[ApiController]
[Route("api/[controller]")]
[Authorize]
public class TasksController : ControllerBase
{
    private readonly AttendWiseDbContext _db;
    private readonly FileStorageService _files;
    private readonly AuditService _audit;

    public TasksController(AttendWiseDbContext db, FileStorageService files, AuditService audit)
    {
        _db = db;
        _files = files;
        _audit = audit;
    }

    private int CurrentUserId => int.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)!);
    private string CurrentRole => User.FindFirstValue(ClaimTypes.Role)!;

    // FR-13: قائمة التاسكات للطالب بحالتها (open / submitted / closed) من الـ View
    [HttpGet("my-tasks")]
    [Authorize(Roles = "student")]
    public async Task<IActionResult> GetMyTasks()
    {
        var tasks = await _db.StudentTasksView
            .Where(t => t.StudentId == CurrentUserId)
            .OrderBy(t => t.Deadline)
            .ToListAsync();

        return Ok(tasks);
    }

    // FR-09 & FR-20: إنشاء تاسك جديد + إرسال إشعارات تلقائية لكل طلاب السكشن
    [HttpPost]
    [Authorize(Roles = "doctor,ta")]
    public async Task<IActionResult> CreateTask([FromBody] CreateTaskRequest req)
    {
        bool isAssigned = await _db.SectionStaff
            .AnyAsync(ss => ss.SectionId == req.SectionId && ss.UserId == CurrentUserId);

        if (!isAssigned)
            return Forbid();

        var task = new TaskItem
        {
            SectionId = req.SectionId,
            Title = req.Title,
            Description = req.Description,
            Deadline = req.Deadline,
            CreatedBy = CurrentUserId
        };

        _db.Tasks.Add(task);
        await _db.SaveChangesAsync();

        // إرسال إشعار new_task لكل طلاب السكشن
        var studentIds = await _db.Enrollments
            .Where(e => e.SectionId == req.SectionId)
            .Select(e => e.StudentId)
            .ToListAsync();

        var notifications = studentIds.Select(sid => new Notification
        {
            UserId = sid,
            TaskId = task.Id,
            Type = "new_task",
            Message = $"New task '{task.Title}' published. Deadline: {task.Deadline:yyyy-MM-dd HH:mm}."
        });

        _db.Notifications.AddRange(notifications);
        await _db.SaveChangesAsync();

        await _audit.LogAsync(CurrentUserId, "publish_task", "tasks", task.Id);

        return Ok(task);
    }

    // FR-10: رفع مرفقات للتاسك (PDF, ZIP, إلخ)
    [HttpPost("{taskId}/attachments")]
    [Authorize(Roles = "doctor,ta")]
    public async Task<IActionResult> UploadAttachment(int taskId, IFormFile file)
    {
        var task = await _db.Tasks.FindAsync(taskId);
        if (task == null) return NotFound();

        var relativePath = await _files.SaveFileAsync(file, $"tasks/{taskId}");

        var attachment = new TaskAttachment
        {
            TaskId = taskId,
            FileName = file.FileName,
            FilePath = relativePath
        };

        _db.TaskAttachments.Add(attachment);
        await _db.SaveChangesAsync();

        return Ok(attachment);
    }

    // FR-11 & FR-22: تعديل التاسك ولو الديدلاين اتغير يتبعت إشعار deadline_changed
    [HttpPut("{taskId}")]
    [Authorize(Roles = "doctor,ta")]
    public async Task<IActionResult> UpdateTask(int taskId, [FromBody] UpdateTaskRequest req)
    {
        var task = await _db.Tasks.FindAsync(taskId);
        if (task == null) return NotFound();

        bool deadlineChanged = task.Deadline != req.Deadline;

        task.Title = req.Title;
        task.Description = req.Description;
        task.Deadline = req.Deadline;

        await _db.SaveChangesAsync();

        if (deadlineChanged)
        {
            var studentIds = await _db.Enrollments
                .Where(e => e.SectionId == task.SectionId)
                .Select(e => e.StudentId)
                .ToListAsync();

            var notices = studentIds.Select(sid => new Notification
            {
                UserId = sid,
                TaskId = task.Id,
                Type = "deadline_changed",
                Message = $"Deadline for '{task.Title}' changed to {task.Deadline:yyyy-MM-dd HH:mm}."
            });

            _db.Notifications.AddRange(notices);
            await _db.SaveChangesAsync();
        }

        await _audit.LogAsync(CurrentUserId, "edit_task", "tasks", task.Id);
        return Ok(task);
    }

    // FR-12: حذف تاسك
    [HttpDelete("{taskId}")]
    [Authorize(Roles = "doctor,ta")]
    public async Task<IActionResult> DeleteTask(int taskId)
    {
        var task = await _db.Tasks.Include(t => t.Attachments).FirstOrDefaultAsync(t => t.Id == taskId);
        if (task == null) return NotFound();

        foreach (var att in task.Attachments)
            _files.DeleteFileIfExists(att.FilePath);

        _db.Tasks.Remove(task);
        await _db.SaveChangesAsync();

        await _audit.LogAsync(CurrentUserId, "delete_task", "tasks", taskId);
        return Ok(new { message = "Task deleted." });
    }
}