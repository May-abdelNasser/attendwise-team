namespace AttendWise.API.Services;

public class FileStorageService
{
    private readonly string _rootPath;

    public FileStorageService(IConfiguration config, IWebHostEnvironment env)
    {
        var folder = config["FileStorage:RootPath"] ?? "Uploads";
        _rootPath = Path.Combine(env.ContentRootPath, folder);
        Directory.CreateDirectory(_rootPath);
    }

    public async Task<string> SaveFileAsync(IFormFile file, string subFolder)
    {
        var targetDir = Path.Combine(_rootPath, subFolder);
        Directory.CreateDirectory(targetDir);

        var safeFileName = $"{Guid.NewGuid():N}_{Path.GetFileName(file.FileName)}";
        var fullPath = Path.Combine(targetDir, safeFileName);

        using var stream = new FileStream(fullPath, FileMode.Create);
        await file.CopyToAsync(stream);

        // نرجع المسار النسبي عشان يتخزن في الداتابيز
        return Path.Combine(subFolder, safeFileName).Replace("\\", "/");
    }

    public void DeleteFileIfExists(string relativePath)
    {
        if (string.IsNullOrWhiteSpace(relativePath)) return;
        var fullPath = Path.Combine(_rootPath, relativePath);
        if (File.Exists(fullPath))
        {
            File.Delete(fullPath);
        }
    }

    public string GetFullPath(string relativePath) => Path.Combine(_rootPath, relativePath);
}