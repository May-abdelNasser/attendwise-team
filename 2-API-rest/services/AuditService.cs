using AttendWise.API.Data;
using AttendWise.API.Models;

namespace AttendWise.API.Services;

public class AuditService
{
    private readonly AttendWiseDbContext _db;
    private readonly IHttpContextAccessor _http;

    public AuditService(AttendWiseDbContext db, IHttpContextAccessor http)
    {
        _db = db;
        _http = http;
    }

    public async Task LogAsync(int? userId, string action, string? targetType = null, int? targetId = null)
    {
        var ip = _http.HttpContext?.Connection?.RemoteIpAddress?.ToString();
        _db.AuditLogs.Add(new AuditLog
        {
            UserId = userId,
            Action = action,
            TargetType = targetType,
            TargetId = targetId,
            IpAddress = ip
        });
        await _db.SaveChangesAsync();
    }
}