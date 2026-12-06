using System.Globalization;
using System.Security.Claims;
using AttendWise.API.Data;
using AttendWise.API.Models;
using AttendWise.API.Services;
using CsvHelper;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendWise.API.Controllers;

[ApiController]
[Route("api/[controller]")]
[Authorize]
public class SubmissionsController : ControllerBase
{
    private readonly AttendWiseDbContext _db;
    private readonly FileStorageService _files;
    private readonly AuditService _audit;

    public SubmissionsController(AttendWiseDbContext db, FileStorageService files, AuditService audit)
    {
        _db = db;
        _files = files;
        _audit = audit;
    }

    private int CurrentUserId => int.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)!);

    // FR-14, FR-16, FR-17, FR-18: رفع أو استبدال تسليم الطالب
    [HttpPost("task/{taskId}")]
    [Authorize(Roles = "student")]
    public async Task<IActionResult> SubmitOrReplace(int taskId, IFormFile file)
    {
        if (file == null || file.Length == 0)
            return BadRequest(new { message = "Submission file is required." });

        // 1. نرفع الملف الجديد الأول على السيرفر (FR-16)
        var newRelativePath = await _files.SaveFileAsync(file, $"submissions/task_{taskId}");

        try
        {
            var existing = await _db.Submissions
                .FirstOrDefaultAsync(s => s.TaskId == taskId && s.StudentId == CurrentUserId);

            string? oldFilePath = existing?.FilePath;

            if (existing == null)
            {
                _db.Submissions.Add(new Submission
                {
                    TaskId = taskId,
                    StudentId = CurrentUserId,
                    FileName = file.FileName,
                    FilePath = newRelativePath
                });
            }
            else
            {
                existing.FileName = file.FileName;
                existing.FilePath = newRelativePath;
            }

            // الداتابيز Trigger هيرفض العملية لو الديدلاين عدى (Error 50001 / 50003) أو مش مسجل (50002)
            await _db.SaveChangesAsync();

            // 2. بعد نجاح الداتابيز، نحذف الملف القديم لو كان موجود
            if (!string.IsNullOrEmpty(oldFilePath))
                _files.DeleteFileIfExists(oldFilePath);

            await _audit.LogAsync(CurrentUserId, "upload_submission", "tasks", taskId);

            return Ok(new { message = "Submission uploaded successfully.", fileName = file.FileName });
        }
        catch (DbUpdateException ex) when (ex.InnerException is SqlException sqlEx)
        {
            // لو الداتابيز رفضت العملية، نمسح الملف الجديد اللي اترفع عشان منسيبش ملفات ملهاش لازمة
            _files.DeleteFileIfExists(newRelativePath);

            return sqlEx.Number switch
            {
                50001 or 50003 => BadRequest(new { message = "Deadline passed: submission rejected." }),
                50002 => StatusCode(403, new { message = "You are not enrolled in this task section." }),
                _ => StatusCode(500, new { message = "Database error occurred." })
            };
        }
    }

    // FR-24: تقرير مين سلم ومين مسلمش من الـ View مباشرة
    [HttpGet("task/{taskId}/report")]
    [Authorize(Roles = "doctor,ta,admin")]
    public async Task<IActionResult> GetTaskReport(int taskId)
    {
        var report = await _db.TaskSubmissionStatusView
            .Where(r => r.TaskId == taskId)
            .OrderBy(r => r.StudentName)
            .ToListAsync();

        return Ok(report);
    }

    // FR-25: تصدير التقرير كـ CSV
    [HttpGet("task/{taskId}/export-csv")]
    [Authorize(Roles = "doctor,ta,admin")]
    public async Task<IActionResult> ExportReportCsv(int taskId)
    {
        var report = await _db.TaskSubmissionStatusView
            .Where(r => r.TaskId == taskId)
            .OrderBy(r => r.StudentName)
            .ToListAsync();

        using var ms = new MemoryStream();
       
        using var writer = new StreamWriter(ms);
        using var csv = new CsvWriter(writer, CultureInfo.InvariantCulture, true);
        csv.WriteRecords(report);
        await writer.FlushAsync();

        await _audit.LogAsync(CurrentUserId, "csv_export", "tasks", taskId);

        return File(ms.ToArray(), "text/csv", $"task_{taskId}_submissions.csv");
    }

    // FR-19: تحميل ملف تسليم طالب
    [HttpGet("{submissionId}/download")]
    [Authorize(Roles = "doctor,ta,admin")]
    public async Task<IActionResult> DownloadSubmission(int submissionId)  
    {
        var sub = await _db.Submissions.FindAsync(submissionId);
        if (sub == null) return NotFound();

        var fullPath = _files.GetFullPath(sub.FilePath);
        if (!System.IO.File.Exists(fullPath))
            return NotFound(new { message = "File not found on server." });

        await _audit.LogAsync(CurrentUserId, "download_submission", "submissions", submissionId);

        var bytes = await System.IO.File.ReadAllBytesAsync(fullPath);
        return File(bytes, "application/octet-stream", sub.FileName);
    }
}