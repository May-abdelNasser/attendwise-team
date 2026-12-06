# AttendWise

AttendWise is a university attendance-management web app built as a course project. It gives each role its own dashboard for managing courses, tasks, submissions and attendance records, with role-based access for students, doctors, teaching assistants and admins.

## What it does

- **Students** — dashboard, courses, course details, tasks and task details, submitting work with file uploads, submission history, notifications and profile.
- **Doctors** — dashboard of their courses, a submissions view showing who submitted and who is late, and bulk download of student files.
- **Teaching assistants** — a TA dashboard over the same data.
- **Admins** — dashboards for users and courses, plus account management.

## Architecture

The project has two parts that talk over HTTP:

| Part | Stack | Location |
|---|---|---|
| REST API | ASP.NET Core (net11.0), EF Core, SQL Server, JWT auth, Swagger | `AttendWise.API/` |
| Student web module | Node.js (LTS 20/22), Express 5, EJS, express-session, Multer | `student-module/` |

### API

- `Controllers/` — `AuthController`, `TasksController`, `SubmissionsController`, `NotificationsController`, `AdminController`.
- `DIOs/ApiDtos.cs` — request/response DTOs.
- `Data/AttendWiseDbContext.cs` — EF Core context.
- `Models/` — database entities and view models.
- `services/` — `AuditService`, `FileStorageService`, `ReminderBackgroundService`.
- JWT bearer authentication, CORS open for the front end, Swagger UI in development.

### Student module

The student screens are server-rendered EJS pages served by Express, so they can run standalone while the rest of the app is being built:

- `routes/student.js` — Express router mounted at `/student`.
- `services/` — business rules and view-ready data.
- `data/studentRepository.js` — data-access layer; the only file to swap for a real database.
- `views/student/` — 10 screens plus partials.
- `public/css/student.css`, `public/js/student.js` — styling and row/toast/upload behaviour.
- `middleware/` — auth adapter and Multer upload config.

Run it alone for development:

```bash
npm install
node dev/studentStandalone.js
```

Then open http://localhost:3000 — it starts with a fake login so the module works before the shared auth exists.

## Running the API

1. Create the database with `attendwise_schema_sqlserver.sql` on SQL Server.
2. Set the connection string and the JWT key in `appsettings.json` (do not commit real secrets).
3. From the solution folder:

```bash
dotnet restore
dotnet run
```

Swagger is available at `/swagger` in development.

## Database

The SQL Server schema and the migration scripts are in `sql/`. They create the tables for users, courses, tasks, submissions, notifications and the audit log.

## Demo data

All names, student IDs and submissions in the demo are mock data, not real student records.

## Team

Built by the AttendWise team as a university course project.
