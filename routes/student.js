'use strict';
/**
 * routes/student.js
 * Student module router. Mounted by the shared server.js as:
 *
 *     app.use('/student', require('./routes/student'));
 *
 * Routes (all under /student, all require a logged-in user with role "student"):
 *   GET  /                                   -> redirect to /dashboard
 *   GET  /dashboard
 *   GET  /courses
 *   GET  /courses/:courseId
 *   GET  /tasks                              ?status=not-submitted|submitted|closed  &q=search
 *   GET  /tasks/:taskId
 *   GET  /tasks/:taskId/submit
 *   POST /tasks/:taskId/submit               multipart: file, comment
 *   GET  /tasks/:taskId/attachments/:attachmentId
 *   GET  /submissions                        ?status=submitted|closed   (Submission History)
 *   GET  /submissions/:taskId/file
 *   GET  /calendar                           ?month=YYYY-MM
 *   GET  /notifications                      ?filter=unread|reminders|submissions
 *   POST /notifications/read-all
 *   GET  /notifications/:notificationId/open
 *   GET  /profile
 *   POST /profile/settings                   JSON: { deadlineReminders?, newTaskAlerts?, emailNotifications? }
 */

const express = require('express');
const service = require('../services/studentService');
const guard = require('../middleware/studentGuard');
const { receiveSubmissionFile } = require('../middleware/studentUpload');

const router = express.Router();
const BASE = '/student';
const { StudentError } = service;

/* ------------------------------------------------------------------ */
/* Helpers                                                             */
/* ------------------------------------------------------------------ */

const wrap = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

function setFlash(req, type, message) {
  if (req.session) req.session.studentFlash = { type, message };
}

function takeFlash(req) {
  const flash = req.session && req.session.studentFlash;
  if (flash) delete req.session.studentFlash;
  return flash || null;
}

/** Renders views/student/<view>.ejs inside the shared Student shell (sidebar + top bar). */
function render(req, res, view, { title, active, q }, page) {
  res.render(`student/${view}`, {
    shell: service.getShell(req.student, { title, active, q }),
    page: page || {},
  });
}

function sendFile(res, next, file) {
  if (file.absolutePath) {
    return res.download(file.absolutePath, file.fileName, (err) => {
      if (err && !res.headersSent) next(err);
    });
  }
  res.attachment(file.fileName);
  res.set('Content-Type', file.contentType);
  res.set('X-Content-Type-Options', 'nosniff');
  return res.send(file.buffer);
}

/* ------------------------------------------------------------------ */
/* Access control + request setup                                      */
/* ------------------------------------------------------------------ */

router.use(guard); // shared auth: logged in + role "student"
router.use(express.json());
router.use(express.urlencoded({ extended: true }));

router.use(
  wrap(async (req, res, next) => {
    req.student = await service.resolveStudent(req.session && req.session.user);
    res.locals.logoutUrl = process.env.LOGOUT_URL || '/logout';
    res.locals.changePasswordUrl = process.env.CHANGE_PASSWORD_URL || '';
    res.locals.flash = req.method === 'GET' ? takeFlash(req) : null;
    next();
  })
);

/* ------------------------------------------------------------------ */
/* Pages                                                               */
/* ------------------------------------------------------------------ */

router.get('/', (req, res) => res.redirect(`${BASE}/dashboard`));

router.get(
  '/dashboard',
  wrap(async (req, res) => {
    const page = await service.getDashboard(req.student);
    render(req, res, 'dashboard', { title: 'Student Dashboard', active: 'dashboard' }, page);
  })
);

router.get(
  '/courses',
  wrap(async (req, res) => {
    const page = await service.getCourses(req.student);
    render(req, res, 'courses', { title: 'My Courses', active: 'courses' }, page);
  })
);

router.get(
  '/courses/:courseId',
  wrap(async (req, res) => {
    const page = await service.getCourseDetails(req.student, req.params.courseId);
    render(req, res, 'course-details', { title: 'Course Details', active: 'courses' }, page);
  })
);

router.get(
  '/tasks',
  wrap(async (req, res) => {
    const page = await service.getTasks(req.student, { status: req.query.status, q: req.query.q });
    render(req, res, 'tasks', { title: 'Tasks List', active: 'tasks', q: page.query }, page);
  })
);

router.get(
  '/tasks/:taskId',
  wrap(async (req, res) => {
    const page = await service.getTaskDetails(req.student, req.params.taskId);
    render(req, res, 'task-details', { title: 'Task Details', active: 'tasks' }, page);
  })
);

router.get(
  '/tasks/:taskId/submit',
  wrap(async (req, res) => {
    let page;
    try {
      page = await service.getSubmitPage(req.student, req.params.taskId);
    } catch (err) {
      if (err.code === 'CLOSED') {
        setFlash(req, 'error', err.message);
        return res.redirect(`${BASE}/tasks/${encodeURIComponent(req.params.taskId)}`);
      }
      throw err;
    }
    return render(req, res, 'submit', { title: 'Submit Assignment', active: 'tasks' }, page);
  })
);

/** Runs BEFORE multer so a closed/unknown task never gets a file written to disk. */
const precheckSubmission = wrap(async (req, res, next) => {
  try {
    await service.getSubmitPage(req.student, req.params.taskId);
    next();
  } catch (err) {
    if (err.code === 'CLOSED') {
      setFlash(req, 'error', err.message);
      return res.redirect(`${BASE}/tasks/${encodeURIComponent(req.params.taskId)}`);
    }
    return next(err);
  }
});

router.post(
  '/tasks/:taskId/submit',
  precheckSubmission,
  receiveSubmissionFile,
  wrap(async (req, res) => {
    const { taskId } = req.params;
    const formUrl = `${BASE}/tasks/${encodeURIComponent(taskId)}/submit`;

    if (req.uploadError) {
      setFlash(req, 'error', req.uploadError);
      return res.redirect(formUrl);
    }

    try {
      const result = await service.submitAssignment(req.student, taskId, {
        file: req.file,
        comment: req.body && req.body.comment,
      });
      setFlash(req, 'success', result.replaced ? 'Submission replaced.' : 'Submission received.');
      return res.redirect(`${BASE}/submissions`);
    } catch (err) {
      if (err instanceof StudentError && err.status !== 404) {
        setFlash(req, 'error', err.message);
        return res.redirect(err.code === 'CLOSED' ? `${BASE}/tasks/${encodeURIComponent(taskId)}` : formUrl);
      }
      throw err;
    }
  })
);

router.get(
  '/tasks/:taskId/attachments/:attachmentId',
  wrap(async (req, res, next) => {
    const file = await service.getAttachmentFile(req.student, req.params.taskId, req.params.attachmentId);
    sendFile(res, next, file);
  })
);

router.get(
  '/submissions',
  wrap(async (req, res) => {
    const page = await service.getSubmissionHistory(req.student, { status: req.query.status });
    render(req, res, 'history', { title: 'Submission History', active: 'submissions' }, page);
  })
);

router.get(
  '/submissions/:taskId/file',
  wrap(async (req, res, next) => {
    const file = await service.getSubmissionFile(req.student, req.params.taskId);
    sendFile(res, next, file);
  })
);

router.get(
  '/calendar',
  wrap(async (req, res) => {
    const page = await service.getCalendar(req.student, req.query.month);
    render(req, res, 'calendar', { title: 'Calendar', active: 'calendar' }, page);
  })
);

router.get(
  '/notifications',
  wrap(async (req, res) => {
    const page = await service.getNotifications(req.student, { filter: req.query.filter });
    render(req, res, 'notifications', { title: 'Student Notifications', active: 'notifications' }, page);
  })
);

router.post(
  '/notifications/read-all',
  wrap(async (req, res) => {
    await service.markAllNotificationsRead(req.student);
    setFlash(req, 'success', 'All notifications marked as read.');
    res.redirect(`${BASE}/notifications`);
  })
);

router.get(
  '/notifications/:notificationId/open',
  wrap(async (req, res) => {
    const target = await service.openNotification(req.student, req.params.notificationId);
    res.redirect(target);
  })
);

router.get(
  '/profile',
  wrap(async (req, res) => {
    const page = await service.getProfile(req.student);
    render(req, res, 'profile', { title: 'Student Profile', active: 'profile' }, page);
  })
);

router.post(
  '/profile/settings',
  wrap(async (req, res) => {
    try {
      const settings = await service.updateSettings(req.student, req.body || {});
      res.json({ ok: true, settings });
    } catch (err) {
      if (err instanceof StudentError) return res.status(err.status).json({ ok: false, message: err.message });
      throw err;
    }
  })
);

/* ------------------------------------------------------------------ */
/* Errors (only for /student/*)                                        */
/* ------------------------------------------------------------------ */

router.use((req, res, next) => next(new StudentError(404, 'We could not find that page.', 'NOT_FOUND')));

// eslint-disable-next-line no-unused-vars
router.use((err, req, res, next) => {
  if (!(err instanceof StudentError)) return next(err); // let the shared error handler deal with it

  const wantsJson = req.xhr || (req.headers.accept || '').includes('application/json');
  if (wantsJson) return res.status(err.status).json({ ok: false, message: err.message });
  if (!req.student) return res.status(err.status).send(err.message);

  res.status(err.status);
  return render(
    req,
    res,
    'error',
    { title: err.status === 404 ? 'Not found' : 'Access denied', active: '' },
    { status: err.status, heading: err.status === 404 ? 'Page not found' : 'Access denied', message: err.message }
  );
});

module.exports = router;
