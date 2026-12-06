using AttendWise.API.Data;
using AttendWise.API.Models;
using Microsoft.EntityFrameworkCore;

namespace AttendWise.API.Services;

public class ReminderBackgroundService : BackgroundService
{
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<ReminderBackgroundService> _logger;

    public ReminderBackgroundService(IServiceScopeFactory scopeFactory, ILogger<ReminderBackgroundService> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                using var scope = _scopeFactory.CreateScope();
                var db = scope.ServiceProvider.GetRequiredService<AttendWiseDbContext>();

                var pending = await db.PendingRemindersView.ToListAsync(stoppingToken);

                foreach (var item in pending)
                {
                    bool alreadySent = await db.Notifications.AnyAsync(n =>
                        n.UserId == item.StudentId &&
                        n.TaskId == item.TaskId &&
                        n.Type == "reminder_24h", stoppingToken);

                    if (!alreadySent)
                    {
                        db.Notifications.Add(new Notification
                        {
                            UserId = item.StudentId,
                            TaskId = item.TaskId,
                            Type = "reminder_24h",
                            Message = $"Reminder: Task '{item.Title}' is due on {item.Deadline:yyyy-MM-dd HH:mm}."
                        });
                    }
                }

                await db.SaveChangesAsync(stoppingToken);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Error running 24h reminder background job.");
            }

            await Task.Delay(TimeSpan.FromMinutes(15), stoppingToken);
        }
    }
}