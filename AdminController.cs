using System.Globalization;
using System.Security.Claims;
using AttendWise.API.Data;
using AttendWise.API.DTOs;
using AttendWise.API.Models;
using AttendWise.API.Services;
using CsvHelper;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendWise.API.Controllers;

[ApiController]
[Route("api/[controller]")]
[Authorize(Roles = "admin")]
public class AdminController : ControllerBase
{
    private readonly AttendWiseDbContext _db;
    private readonly AuditService _audit;

    public AdminController(AttendWiseDbContext db, AuditService audit)
    {
        _db = db;
        _audit = audit;
    }

    private int CurrentUserId => int.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)!);

    // FR-26: Admin Overview من الـ View مباشرة
    [HttpGet("overview")]
    public async Task<IActionResult> GetOverview()
    {
        var overview = await _db.AdminOverviewView.ToListAsync();
        return Ok(overview);
    }

    // FR-01: إنشاء مستخدم جديد (نلاحظ إن national_id مش بيرجع في الـ Response)
    [HttpPost("users")]
    public async Task<IActionResult> CreateUser([FromBody] CreateUserRequest req)
    {
        var allowedRoles = new[] { "admin", "doctor", "ta", "student" };
        if (!allowedRoles.Contains(req.Role.ToLower()))
            return BadRequest(new { message = "Invalid role." });

        if (req.NationalId.Length != 14)
            return BadRequest(new { message = "National ID must be exactly 14 digits." });

        var user = new User
        {
            Name = req.Name,
            NationalId = req.NationalId,
            Username = req.Username,
            PasswordHash = BCrypt.Net.BCrypt.HashPassword(req.Password),
            Role = req.Role.ToLower(),
            IsActive = true
        };

        _db.Users.Add(user);
        await _db.SaveChangesAsync();

        return Ok(new { user.Id, user.Name, user.Username, user.Role, user.IsActive });
    }

    // FR-03: تفعيل / تعطيل الحساب بدل الحذف
    [HttpPatch("users/{id}/toggle-active")]
    public async Task<IActionResult> ToggleUserActive(int id)
    {
        var user = await _db.Users.FindAsync(id);
        if (user == null) return NotFound();

        user.IsActive = !user.IsActive;
        await _db.SaveChangesAsync();

        return Ok(new { user.Id, user.Username, user.IsActive });
    }

    // FR-05: المواد والسكاشن
    [HttpPost("courses")]
    public async Task<IActionResult> CreateCourse([FromBody] CreateCourseRequest req)
    {
        var course = new Course { Code = req.Code, Name = req.Name };
        _db.Courses.Add(course);
        await _db.SaveChangesAsync();
        return Ok(course);
    }

    [HttpPost("sections")]
    public async Task<IActionResult> CreateSection([FromBody] CreateSectionRequest req)
    {
        var section = new Section { CourseId = req.CourseId, Name = req.Name };
        _db.Sections.Add(section);
        await _db.SaveChangesAsync();
        return Ok(section);
    }

    // FR-06: تعيين دكتور أو معيد لسكشن (التحقق من الرول زي ما السكيما طالبة)
    [HttpPost("sections/assign-staff")]
    public async Task<IActionResult> AssignStaff([FromBody] AssignStaffRequest req)
    {
        var staff = await _db.Users.FindAsync(req.UserId);
        if (staff == null || (staff.Role != "doctor" && staff.Role != "ta"))
            return BadRequest(new { message = "User must have role 'doctor' or 'ta'." });

        _db.SectionStaff.Add(new SectionStaff { SectionId = req.SectionId, UserId = req.UserId });
        await _db.SaveChangesAsync();
        return Ok(new { message = "Staff assigned to section successfully." });
    }

    // FR-07: رفع ملف CSV لتسجيل الطلاب في سكشن
    // الأعمدة المتوقعة في CSV: Name,NationalId,Username
    [HttpPost("sections/{sectionId}/import-students")]
    public async Task<IActionResult> ImportStudentsCsv(int sectionId, IFormFile file)
    {
        if (file == null || file.Length == 0)
            return BadRequest(new { message = "CSV file is required." });

        var section = await _db.Sections.FindAsync(sectionId);
        if (section == null) return NotFound(new { message = "Section not found." });

       
        using var reader = new StreamReader(file.OpenReadStream());
        using var csv = new CsvReader(reader, CultureInfo.InvariantCulture, true);
        var records = csv.GetRecords<StudentCsvRow>().ToList();

        int addedCount = 0, enrolledCount = 0;

        foreach (var row in records)
        {
            if (string.IsNullOrWhiteSpace(row.NationalId) || row.NationalId.Length != 14)
                continue;

            var student = await _db.Users.FirstOrDefaultAsync(u =>
                u.NationalId == row.NationalId || u.Username == row.Username);

            if (student == null)
            {
                student = new User
                {
                    Name = row.Name,
                    NationalId = row.NationalId,
                    Username = row.Username,
                    PasswordHash = BCrypt.Net.BCrypt.HashPassword(row.NationalId),
                    Role = "student",
                    IsActive = true
                };
                _db.Users.Add(student);
                await _db.SaveChangesAsync();
                addedCount++;
            }

            bool isEnrolled = await _db.Enrollments
                .AnyAsync(e => e.StudentId == student.Id && e.SectionId == sectionId);

            if (!isEnrolled)
            {
                _db.Enrollments.Add(new Enrollment { StudentId = student.Id, SectionId = sectionId });
                enrolledCount++;
            }
        }

        await _db.SaveChangesAsync();
        await _audit.LogAsync(CurrentUserId, "csv_import", "sections", sectionId);

        return Ok(new { message = "CSV processed.", newStudentsCreated = addedCount, studentsEnrolled = enrolledCount });
    }
}