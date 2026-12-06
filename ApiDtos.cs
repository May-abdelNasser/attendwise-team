namespace AttendWise.API.DTOs;

public record LoginRequest(string Username, string Password);
public record LoginResponse(string Token, int UserId, string Name, string Username, string Role);

public record ForgotPasswordRequest(string Username, string NationalId);
public record ResetPasswordRequest(string Token, string NewPassword);

public record CreateUserRequest(string Name, string NationalId, string Username, string Password, string Role);
public record CreateCourseRequest(string Code, string Name);
public record CreateSectionRequest(int CourseId, string Name);
public record AssignStaffRequest(int SectionId, int UserId);

public record CreateTaskRequest(int SectionId, string Title, string? Description, DateTime Deadline);
public record UpdateTaskRequest(string Title, string? Description, DateTime Deadline);

public class StudentCsvRow
{
    public string Name { get; set; } = string.Empty;
    public string NationalId { get; set; } = string.Empty;
    public string Username { get; set; } = string.Empty;
}