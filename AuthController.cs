using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using AttendWise.API.Data;
using BCrypt.Net;
using System.Security.Claims;
using AttendWise.API.DTOs;
using AttendWise.API.Models;
using AttendWise.API.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;

namespace AttendWise.API.Controllers;

[ApiController]
[Route("api/[controller]")]
public class AuthController : ControllerBase
{
    private readonly AttendWiseDbContext _db;
    private readonly IConfiguration _config;
    private readonly AuditService _audit;

    public AuthController(AttendWiseDbContext db, IConfiguration config, AuditService audit)
    {
        _db = db;
        _config = config;
        _audit = audit;
    }

    [HttpPost("login")]
    public async Task<IActionResult> Login([FromBody] LoginRequest req)
    {
        var user = await _db.Users.FirstOrDefaultAsync(u => u.Username == req.Username);

        // ملاحظة: لو بتجرب بالبيانات التجريبية في الداتابيز اللي الباسورد بتاعها CHANGE_ME_HASH
        bool validPassword = user != null && (
            user.PasswordHash == "CHANGE_ME_HASH" && req.Password == "123456" ||
            (user.PasswordHash != "CHANGE_ME_HASH" && BCrypt.Net.BCrypt.Verify(req.Password, user.PasswordHash))
        );

        if (user == null || !validPassword)
        {
            await _audit.LogAsync(user?.Id, "login_failed", "users", user?.Id);
            return Unauthorized(new { message = "Invalid username or password." });
        }

        if (!user.IsActive) // FR-03
            return StatusCode(403, new { message = "Account is deactivated. Contact administrator." });

        var token = GenerateJwt(user);
        await _audit.LogAsync(user.Id, "login", "users", user.Id);

        return Ok(new LoginResponse(token, user.Id, user.Name, user.Username, user.Role));
    }

    // FR-04: طلب رابط/توكن إعادة تعيين كلمة المرور بالتحقق من الرقم القومي
    [HttpPost("forgot-password")]
    public async Task<IActionResult> ForgotPassword([FromBody] ForgotPasswordRequest req)
    {
        var user = await _db.Users.FirstOrDefaultAsync(u =>
            u.Username == req.Username && u.NationalId == req.NationalId && u.IsActive);

        if (user == null)
            return BadRequest(new { message = "User not found or details do not match." });

        var rawToken = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
        var tokenHash = ComputeSha256(rawToken);

        _db.PasswordResets.Add(new PasswordReset
        {
            UserId = user.Id,
            TokenHash = tokenHash,
            ExpiresAt = DateTime.Now.AddMinutes(30)
        });
        await _db.SaveChangesAsync();

        // في الإنتاج يتبعت إيميل، هنا بنرجعه عشان الفرونت إند يقدر يختبره
        return Ok(new { message = "Reset token generated.", resetToken = rawToken });
    }

    [HttpPost("reset-password")]
    public async Task<IActionResult> ResetPassword([FromBody] ResetPasswordRequest req)
    {
        var tokenHash = ComputeSha256(req.Token);
        var resetRecord = await _db.PasswordResets
            .FirstOrDefaultAsync(r => r.TokenHash == tokenHash && r.UsedAt == null && r.ExpiresAt > DateTime.Now);

        if (resetRecord == null)
            return BadRequest(new { message = "Invalid or expired reset token." });

        var user = await _db.Users.FindAsync(resetRecord.UserId);
        if (user == null) return NotFound();

        user.PasswordHash = BCrypt.Net.BCrypt.HashPassword(req.NewPassword);
        resetRecord.UsedAt = DateTime.Now;
        await _db.SaveChangesAsync();

        return Ok(new { message = "Password updated successfully." });
    }

    private string GenerateJwt(User user)
    {
        var claims = new[]
        {
            new Claim(ClaimTypes.NameIdentifier, user.Id.ToString()),
            new Claim(ClaimTypes.Name, user.Username),
            new Claim(ClaimTypes.Role, user.Role)
        };

        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(_config["Jwt:Key"]!));
        var creds = new SigningCredentials(key, SecurityAlgorithms.HmacSha256);

        var token = new JwtSecurityToken(
            issuer: _config["Jwt:Issuer"],
            audience: _config["Jwt:Audience"],
            claims: claims,
            expires: DateTime.Now.AddMinutes(double.Parse(_config["Jwt:ExpireMinutes"]!)),
            signingCredentials: creds
        );

        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    private static string ComputeSha256(string input)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(input));
        return Convert.ToHexString(bytes).ToLowerInvariant();
    }
}