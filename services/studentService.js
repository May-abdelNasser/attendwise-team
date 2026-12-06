'use strict';
/**
 * services/studentService.js
 * BUSINESS LOGIC for the Student module. Talks to data only through data/studentRepository.js
 * and returns view-ready objects for the EJS templates. No Express objects in here.
 *
 * Rules implemented here:
 *  - a student only sees tasks of courses (and sections) they are enrolled in
 *  - status = Submitted | Not Submitted (deadline not passed) | Closed – Not Submitted
 *  - submissions are accepted until the deadline and can be replaced until then
 *  - file type / size / comment validation
 */

const fs = require('fs');
const path = require('path');
const repo = require('../data/studentRepository');
const fmt = require('./studentFormat');
const { buildDemoFile } = require('./studentDemoFile');

const BASE = '/student';
const UPLOAD_DIR = path.join(__dirname, '..', 'uploads', 'student-submissions');
const MAX_UPLOAD_BYTES = 25 * 1024 * 1024; // hard ceiling used by multer; tasks can be stricter
const MAX_COMMENT_LENGTH = 500;

const STATUS = {
  not_submitted: { label: 'Not Submitted', badge: 'g' },
  submitted: { label: 'Submitted', badge: 's' },
  closed_not_submitted: { label: 'Closed \u2013 Not Submitted', badge: 'r' },
};

const EVENT_COLORS = {
  submitted: { bg: '#ECFDF3', color: '#067647' },
  closed_not_submitted: { bg: '#FEF3F2', color: '#B42318' },
  not_submitted: { bg: '#F3F4F6', color: '#4B5563' },
};

/* ------------------------------------------------------------------ */
/* Errors                                                              */
/* ------------------------------------------------------------------ */

class StudentError extends Error {
  constructor(status, message, code) {
    super(message);
    this.name = 'StudentError';
    this.status = status;
    this.code = code || null;
  }
}
const notFound = (message) => new StudentError(404, message || 'We could not find that page.', 'NOT_FOUND');
const forbidden = (message, code) => new StudentError(403, message || 'You do not have access to this page.', code || 'FORBIDDEN');
const invalid = (message) => new StudentError(400, message, 'INVALID');

/* ------------------------------------------------------------------ */
/* Helpers                                                             */
/* ------------------------------------------------------------------ */

const bootedAt = Date.now();

/**
 * "Now" for the demo. By default it starts at the mock reference date (13 Nov 2026, matching the
 * prototype) and then ticks in real time. STUDENT_NOW=<ISO date> changes the start,
 * STUDENT_NOW=real uses the real clock.
 */
function getNow() {
  const override = process.env.STUDENT_NOW;
  if (override && override.toLowerCase() === 'real') return new Date();
  const base = new Date(override || repo.getReferenceNow());
  if (Number.isNaN(base.getTime())) return new Date();
  return new Date(base.getTime() + (Date.now() - bootedAt));
}

const shortTitle = (title) => String(title).split(':')[0];

function joinTypes(types) {
  const list = types.map((t) => t.toUpperCase());
  if (list.length <= 1) return list.join('');
  return `${list.slice(0, -1).join(', ')} or ${list[list.length - 1]}`;
}

function buildQuery(params) {
  const search = new URLSearchParams();
  Object.entries(params).forEach(([k, v]) => {
    if (v !== undefined && v !== null && v !== '') search.set(k, v);
  });
  const text = search.toString();
  return text ? `?${text}` : '';
}

async function removeStoredFile(storedName) {
  if (!storedName) return;
  try {
    await fs.promises.unlink(path.join(UPLOAD_DIR, path.basename(storedName)));
  } catch (err) {
    if (err.code !== 'ENOENT') console.error('[student] could not delete file:', err.message);
  }
}

/* ------------------------------------------------------------------ */
/* Student / shell                                                     */
/* ------------------------------------------------------------------ */

/**
 * Maps the logged-in session user (from the shared auth) to a student record.
 * Matching order: user.id, user.studentId, user.email. In the demo, any other student account
 * falls back to the default mock student. Set STUDENT_STRICT_USERS=true to disable the fallback.
 */
async function resolveStudent(sessionUser) {
  const user = sessionUser || {};
  let student = null;
  if (user.id !== undefined && user.id !== null) student = await repo.findStudentById(user.id);
  if (!student && user.studentId) student = await repo.findStudentById(user.studentId);
  if (!student && user.email) student = await repo.findStudentByEmail(user.email);
  if (!student && process.env.STUDENT_STRICT_USERS !== 'true') student = await repo.getDefaultStudent();
  if (!student) throw forbidden('No student record is linked to this account.');
  return student;
}

function getShell(student, { title, active, q }) {
  return {
    title,
    active,
    q: q || '',
    user: { name: student.name, initials: fmt.initials(student.name), role: 'Student' },
  };
}

/* ------------------------------------------------------------------ */
/* Task model                                                          */
/* ------------------------------------------------------------------ */

function toTaskItem(task, course, submission, section, now) {
  const deadline = new Date(task.deadline);
  const postedAt = new Date(task.postedAt);
  const isOpen = deadline >= now;
  const submitted = Boolean(submission);
  const status = submitted ? 'submitted' : isOpen ? 'not_submitted' : 'closed_not_submitted';
  const submittedAt = submission ? new Date(submission.submittedAt) : null;

  return {
    id: task.id,
    title: task.title,
    shortTitle: shortTitle(task.title),
    kind: task.kind,
    description: task.description,
    courseId: course.id,
    courseName: course.name,
    courseCode: course.code,
    section,
    createdBy: task.createdBy,
    allowedTypes: task.allowedTypes,
    allowedLabel: joinTypes(task.allowedTypes),
    maxSizeMB: task.maxSizeMB,
    attachments: (task.attachments || []).map((a) => ({
      id: a.id,
      name: a.name,
      meta: `${a.type} \u00b7 ${fmt.formatBytes(a.sizeBytes)} \u00b7 Added by ${a.addedBy}`,
      href: `${BASE}/tasks/${task.id}/attachments/${a.id}`,
    })),

    deadline,
    postedAt,
    isOpen,
    submitted,
    status,
    statusLabel: STATUS[status].label,
    badge: STATUS[status].badge,

    month: fmt.monthUpper(deadline),
    day: fmt.dayNum(deadline),
    deadlineShort: fmt.formatDateTime(deadline), // 18 Nov, 11:59 PM
    deadlineLong: fmt.formatDateTimeLong(deadline), // 18 Nov 2026, 11:59 PM
    deadlineTime: fmt.formatTime(deadline),
    postedLong: fmt.formatDateLong(postedAt),
    timeLeft: fmt.timeLeftLabel(deadline, now), // 5 days left
    timeLeftShort: fmt.timeLeftShort(deadline, now), // 5 days

    href: `${BASE}/tasks/${task.id}`,
    submitHref: `${BASE}/tasks/${task.id}/submit`,
    actionLabel: isOpen && !submitted ? 'Submit' : 'View',

    submission: submission
      ? {
          fileName: submission.fileName,
          sizeLabel: fmt.formatBytes(submission.sizeBytes),
          comment: submission.comment || '',
          submittedAt,
          submittedShort: fmt.formatDateTime(submittedAt),
          downloadHref: `${BASE}/submissions/${task.id}/file`,
        }
      : null,
  };
}

/** Upcoming (open) tasks first by nearest deadline, then past tasks, most recent first. */
function sortTasks(items) {
  const upcoming = items.filter((i) => i.isOpen).sort((a, b) => a.deadline - b.deadline);
  const past = items.filter((i) => !i.isOpen).sort((a, b) => b.deadline - a.deadline);
  return [...upcoming, ...past];
}

async function loadContext(student) {
  const now = getNow();
  const enrollments = await repo.listEnrollments(student.id);
  const courseIds = enrollments.map((e) => e.courseId);
  const [courses, tasks, submissions] = await Promise.all([
    repo.listCoursesByIds(courseIds),
    repo.listTasksByCourseIds(courseIds),
    repo.listSubmissions(student.id),
  ]);

  const sectionByCourse = Object.fromEntries(enrollments.map((e) => [e.courseId, e.section]));
  const courseById = Object.fromEntries(courses.map((c) => [c.id, c]));
  const submissionByTask = Object.fromEntries(submissions.map((s) => [s.taskId, s]));

  const items = tasks
    .filter((t) => !t.sections || t.sections.includes(sectionByCourse[t.courseId]))
    .map((t) => toTaskItem(t, courseById[t.courseId], submissionByTask[t.id], sectionByCourse[t.courseId], now));

  // Courses in enrollment order.
  const orderedCourses = courseIds.map((id) => courseById[id]).filter(Boolean);
  return { now, courses: orderedCourses, courseById, sectionByCourse, items };
}

function countByStatus(items) {
  return {
    all: items.length,
    notSubmitted: items.filter((i) => i.status === 'not_submitted').length,
    submitted: items.filter((i) => i.status === 'submitted').length,
    closed: items.filter((i) => i.status === 'closed_not_submitted').length,
  };
}

function buildCourseSummaries(ctx) {
  return ctx.courses.map((course) => {
    const tasks = ctx.items.filter((i) => i.courseId === course.id);
    const submittedCount = tasks.filter((i) => i.submitted).length;
    const open = tasks.filter((i) => i.isOpen).sort((a, b) => a.deadline - b.deadline);
    return {
      id: course.id,
      code: course.code,
      name: course.name,
      doctor: course.doctor,
      ta: course.ta,
      percent: tasks.length ? Math.round((submittedCount / tasks.length) * 100) : 0,
      openCount: open.length,
      openLabel: fmt.pluralize(open.length, 'open task'),
      nextDue: open.length ? fmt.formatDate(open[0].deadline) : 'None',
      href: `${BASE}/courses/${course.id}`,
    };
  });
}

function findItem(ctx, taskId) {
  const item = ctx.items.find((i) => i.id === taskId);
  if (!item) throw notFound('We could not find that task.');
  return item;
}

/* ------------------------------------------------------------------ */
/* Screens                                                             */
/* ------------------------------------------------------------------ */

async function getDashboard(student) {
  const ctx = await loadContext(student);
  const sorted = sortTasks(ctx.items);
  const counts = countByStatus(ctx.items);

  const dueThisWeek = ctx.items.filter(
    (i) => i.status === 'not_submitted' && fmt.daysBetween(ctx.now, i.deadline) <= 7
  ).length;

  const rows = [
    ...sorted.filter((i) => i.isOpen).slice(0, 4),
    ...sorted.filter((i) => i.status === 'closed_not_submitted').slice(0, 1),
  ].map((i) => ({
    month: i.month,
    day: i.day,
    title: i.title,
    subtitle: `${i.courseName} \u00b7 ${i.isOpen ? `Due ${i.deadlineTime}` : 'Closed'}`,
    statusLabel: i.statusLabel,
    badge: i.badge,
    href: i.href,
  }));

  const notifications = (await repo.listNotifications(student.id)).slice(0, 2).map((n) => ({
    title: n.title,
    subtitle: `${(ctx.courseById[n.courseId] || {}).name || 'Course'} \u00b7 ${fmt.relativeDay(new Date(n.createdAt), ctx.now)}`,
    href: n.taskId ? `${BASE}/tasks/${n.taskId}` : `${BASE}/notifications`,
  }));

  return {
    firstName: student.name.split(' ')[0],
    dueThisWeek,
    dueThisWeekText: dueThisWeek === 0 ? 'You have no tasks due this week.' : `You have ${fmt.pluralize(dueThisWeek, 'task')} due this week.`,
    stats: [
      { label: 'Due this week', value: dueThisWeek },
      { label: 'Not submitted', value: counts.notSubmitted },
      { label: 'Submitted', value: counts.submitted },
      { label: 'Closed \u2013 Not Submitted', value: counts.closed },
    ],
    upcoming: rows,
    courses: buildCourseSummaries(ctx).slice(0, 3),
    reminders: notifications,
  };
}

async function getCourses(student) {
  const ctx = await loadContext(student);
  const term = await repo.getTerm();
  const summaries = buildCourseSummaries(ctx);
  return {
    subtitle: `${term} \u00b7 ${fmt.pluralize(summaries.length, 'enrolled course')}`,
    courses: summaries,
  };
}

async function getCourseDetails(student, courseId) {
  const ctx = await loadContext(student);
  const course = ctx.courseById[courseId];
  if (!course) throw notFound('We could not find that course.');

  const term = await repo.getTerm();
  const tasks = sortTasks(ctx.items.filter((i) => i.courseId === courseId));
  const next = tasks
    .filter((i) => i.isOpen && !i.submitted)
    .sort((a, b) => a.deadline - b.deadline)[0] || null;

  return {
    course: { id: course.id, code: course.code, name: course.name, doctor: course.doctor, ta: course.ta, term },
    section: ctx.sectionByCourse[courseId],
    tasks,
    openCount: tasks.filter((i) => i.isOpen).length,
    next: next
      ? { month: next.month, day: next.day, title: next.shortTitle, timeLeftText: `Due in ${next.timeLeftShort}`, statusLabel: next.statusLabel, badge: next.badge, href: next.href }
      : null,
  };
}

const TASK_FILTERS = {
  all: () => true,
  'not-submitted': (i) => i.status === 'not_submitted',
  submitted: (i) => i.status === 'submitted',
  closed: (i) => i.status === 'closed_not_submitted',
};

async function getTasks(student, { status, q } = {}) {
  const ctx = await loadContext(student);
  const filter = Object.prototype.hasOwnProperty.call(TASK_FILTERS, status) ? status : 'all';
  const query = String(q || '').trim().slice(0, 100);
  const needle = query.toLowerCase();

  let items = sortTasks(ctx.items).filter(TASK_FILTERS[filter]);
  if (needle) {
    items = items.filter((i) =>
      [i.title, i.courseName, i.courseCode].some((text) => text.toLowerCase().includes(needle))
    );
  }

  const counts = countByStatus(ctx.items);
  const chip = (key, label) => ({
    label,
    on: filter === key,
    href: `${BASE}/tasks${buildQuery({ status: key === 'all' ? '' : key, q: query })}`,
  });

  return {
    query,
    filter,
    items,
    chips: [
      chip('all', `All (${counts.all})`),
      chip('not-submitted', `Not Submitted (${counts.notSubmitted})`),
      chip('submitted', `Submitted (${counts.submitted})`),
      chip('closed', `Closed \u2013 Not Submitted (${counts.closed})`),
    ],
  };
}

async function getTaskDetails(student, taskId) {
  const ctx = await loadContext(student);
  const task = findItem(ctx, taskId);
  return {
    task,
    dueLine: task.isOpen
      ? `Due ${task.deadlineLong} \u00b7 ${task.timeLeft}`
      : `Closed on ${task.deadlineLong}`,
    primaryAction: task.isOpen
      ? { label: task.submitted ? 'Replace submission' : 'Submit assignment', href: task.submitHref }
      : null,
  };
}

async function getSubmitPage(student, taskId) {
  const ctx = await loadContext(student);
  const task = findItem(ctx, taskId);
  if (!task.isOpen) {
    throw forbidden('This task is closed. Submissions are no longer accepted.', 'CLOSED');
  }
  return {
    task,
    rules: {
      allowed: task.allowedTypes,
      allowedLabel: task.allowedLabel,
      maxBytes: Math.min(task.maxSizeMB * 1024 * 1024, MAX_UPLOAD_BYTES),
      maxSizeMB: task.maxSizeMB,
      maxComment: MAX_COMMENT_LENGTH,
    },
  };
}

/**
 * Validates and stores a submission. `file` is the object produced by multer (disk storage).
 * Any uploaded file is removed again when validation fails.
 * @returns {{ taskId: string, replaced: boolean }}
 */
async function submitAssignment(student, taskId, { file, comment } = {}) {
  try {
    const ctx = await loadContext(student);
    const task = findItem(ctx, taskId);

    if (!task.isOpen) throw forbidden('This task is closed. Submissions are no longer accepted.', 'CLOSED');
    if (!file) throw invalid('Please choose a file to upload.');

    const originalName = path.basename(String(file.originalname || 'submission'));
    const ext = path.extname(originalName).replace('.', '').toLowerCase();
    if (!task.allowedTypes.includes(ext)) {
      throw invalid(`Only ${joinTypes(task.allowedTypes)} files are accepted for this task.`);
    }
    if (file.size > task.maxSizeMB * 1024 * 1024) {
      throw invalid(`The file is too large. The maximum size is ${task.maxSizeMB} MB.`);
    }

    const note = String(comment || '').trim();
    if (note.length > MAX_COMMENT_LENGTH) {
      throw invalid(`The comment must be ${MAX_COMMENT_LENGTH} characters or fewer.`);
    }

    const { previous } = await repo.saveSubmission({
      taskId,
      studentId: student.id,
      fileName: originalName,
      storedName: file.filename,
      sizeBytes: file.size,
      comment: note,
      submittedAt: ctx.now.toISOString(),
    });

    if (previous && previous.storedName && previous.storedName !== file.filename) {
      await removeStoredFile(previous.storedName);
    }

    await repo.addNotification({
      studentId: student.id,
      type: 'submission',
      title: `Your submission for ${task.shortTitle} was received`,
      subtitle: `${task.courseName} \u00b7 ${fmt.formatDateTime(ctx.now)}`,
      courseId: task.courseId,
      taskId,
      createdAt: ctx.now.toISOString(),
    });

    return { taskId, replaced: Boolean(previous) };
  } catch (err) {
    if (file && file.filename) await removeStoredFile(file.filename);
    throw err;
  }
}

const HISTORY_FILTERS = {
  all: () => true,
  submitted: (i) => i.status === 'submitted',
  closed: (i) => i.status === 'closed_not_submitted',
};

async function getSubmissionHistory(student, { status } = {}) {
  const ctx = await loadContext(student);
  const filter = Object.prototype.hasOwnProperty.call(HISTORY_FILTERS, status) ? status : 'all';

  const relevant = ctx.items.filter((i) => i.submitted || i.status === 'closed_not_submitted');
  const submitted = relevant.filter((i) => i.submitted).sort((a, b) => b.submission.submittedAt - a.submission.submittedAt);
  const closed = relevant.filter((i) => !i.submitted).sort((a, b) => b.deadline - a.deadline);

  const chip = (key, label) => ({ label, on: filter === key, href: `${BASE}/submissions${key === 'all' ? '' : `?status=${key}`}` });
  return {
    filter,
    items: [...submitted, ...closed].filter(HISTORY_FILTERS[filter]),
    chips: [chip('all', 'All'), chip('submitted', 'Submitted'), chip('closed', 'Closed \u2013 Not Submitted')],
  };
}

async function getCalendar(student, monthParam) {
  const ctx = await loadContext(student);
  const match = /^(\d{4})-(0[1-9]|1[0-2])$/.exec(String(monthParam || ''));
  let year = ctx.now.getFullYear();
  let month = ctx.now.getMonth();
  if (match && Number(match[1]) >= 2000 && Number(match[1]) <= 2100) {
    year = Number(match[1]);
    month = Number(match[2]) - 1;
  }

  const key = (y, m) => `${y}-${fmt.pad2(m + 1)}`;
  const daysInMonth = new Date(year, month + 1, 0).getDate();
  const leading = new Date(year, month, 1).getDay(); // 0 = Sunday

  const cells = [];
  for (let i = 0; i < leading; i += 1) cells.push({ blank: true });
  for (let day = 1; day <= daysInMonth; day += 1) {
    const events = ctx.items
      .filter((i) => i.deadline.getFullYear() === year && i.deadline.getMonth() === month && i.deadline.getDate() === day)
      .map((i) => ({
        title: i.title,
        label: i.status === 'submitted' ? `${i.shortTitle} \u00b7 Submitted` : i.status === 'closed_not_submitted' ? `${i.shortTitle} \u00b7 Closed` : i.shortTitle,
        bg: EVENT_COLORS[i.status].bg,
        color: EVENT_COLORS[i.status].color,
        href: i.href,
      }));
    const isToday = ctx.now.getFullYear() === year && ctx.now.getMonth() === month && ctx.now.getDate() === day;
    cells.push({ day, isToday, events });
  }
  while (cells.length % 7 !== 0) cells.push({ blank: true });

  const prev = new Date(year, month - 1, 1);
  const next = new Date(year, month + 1, 1);
  return {
    monthLabel: fmt.formatMonthYear(year, month),
    cells,
    prevMonth: key(prev.getFullYear(), prev.getMonth()),
    nextMonth: key(next.getFullYear(), next.getMonth()),
    todayMonth: key(ctx.now.getFullYear(), ctx.now.getMonth()),
  };
}

const NOTIFICATION_FILTERS = {
  all: () => true,
  unread: (n) => !n.read,
  reminders: (n) => n.type === 'reminder',
  submissions: (n) => n.type === 'submission' || n.type === 'closed',
};

async function getNotifications(student, { filter } = {}) {
  const now = getNow();
  const key = Object.prototype.hasOwnProperty.call(NOTIFICATION_FILTERS, filter) ? filter : 'all';
  const all = await repo.listNotifications(student.id);
  const unread = all.filter((n) => !n.read).length;

  const chip = (k, label) => ({ label, on: key === k, href: `${BASE}/notifications${k === 'all' ? '' : `?filter=${k}`}` });
  return {
    filter: key,
    unread,
    items: all.filter(NOTIFICATION_FILTERS[key]).map((n) => ({
      id: n.id,
      title: n.title,
      subtitle: n.subtitle,
      unread: !n.read,
      when: fmt.relativeDay(new Date(n.createdAt), now),
      href: `${BASE}/notifications/${n.id}/open`,
    })),
    chips: [chip('all', 'All'), chip('unread', `Unread (${unread})`), chip('reminders', 'Reminders'), chip('submissions', 'Submissions')],
  };
}

/** Marks the notification as read and returns where the browser should go next. */
async function openNotification(student, notificationId) {
  const found = await repo.getNotification(student.id, notificationId);
  if (!found) throw notFound('We could not find that notification.');
  await repo.markNotificationRead(student.id, notificationId);
  return found.taskId ? `${BASE}/tasks/${found.taskId}` : `${BASE}/notifications`;
}

async function markAllNotificationsRead(student) {
  return repo.markAllNotificationsRead(student.id);
}

async function getProfile(student) {
  const now = getNow();
  const settings = await repo.getSettings(student.id);
  return {
    student: {
      name: student.name,
      initials: fmt.initials(student.name),
      email: student.email,
      studentCode: student.studentCode,
      faculty: student.faculty,
      year: student.year,
      section: student.section,
    },
    passwordChanged: fmt.timeAgoCoarse(new Date(student.passwordChangedAt), now),
    settings: [
      { key: 'deadlineReminders', label: 'Deadline reminders', help: 'Notify me before a task is due', on: Boolean(settings.deadlineReminders) },
      { key: 'newTaskAlerts', label: 'New task alerts', help: 'Notify me when a task is posted', on: Boolean(settings.newTaskAlerts) },
      { key: 'emailNotifications', label: 'Email notifications', help: 'Send reminders to my university email', on: Boolean(settings.emailNotifications) },
    ],
  };
}

const SETTING_KEYS = ['deadlineReminders', 'newTaskAlerts', 'emailNotifications'];

async function updateSettings(student, patch) {
  const clean = {};
  Object.keys(patch || {}).forEach((key) => {
    if (!SETTING_KEYS.includes(key)) return;
    if (typeof patch[key] !== 'boolean') throw invalid('Settings must be true or false.');
    clean[key] = patch[key];
  });
  if (!Object.keys(clean).length) throw invalid('No valid setting was provided.');
  return repo.updateSettings(student.id, clean);
}

/* ------------------------------------------------------------------ */
/* Downloads                                                           */
/* ------------------------------------------------------------------ */

/** Task attachment (uploaded by the Doctor/TA module). Mock data has no stored file yet. */
async function getAttachmentFile(student, taskId, attachmentId) {
  const ctx = await loadContext(student);
  const task = findItem(ctx, taskId);
  const attachment = task.attachments.find((a) => a.id === attachmentId);
  if (!attachment) throw notFound('We could not find that attachment.');
  const demo = buildDemoFile(attachment.name, 'This attachment is mock data from the Student module.');
  return { fileName: attachment.name, contentType: demo.contentType, buffer: demo.buffer };
}

/** The student's own submitted file: a real file on disk, or a placeholder for seeded data. */
async function getSubmissionFile(student, taskId) {
  const ctx = await loadContext(student);
  const task = findItem(ctx, taskId);
  if (!task.submission) throw notFound('You have not submitted a file for this task.');

  const record = await repo.getSubmission(student.id, taskId);
  if (record.storedName) {
    const absolutePath = path.join(UPLOAD_DIR, path.basename(record.storedName));
    if (fs.existsSync(absolutePath)) return { fileName: record.fileName, absolutePath };
  }
  const demo = buildDemoFile(record.fileName, 'This submission is mock data from the Student module.');
  return { fileName: record.fileName, contentType: demo.contentType, buffer: demo.buffer };
}

module.exports = {
  StudentError,
  UPLOAD_DIR,
  MAX_UPLOAD_BYTES,
  MAX_COMMENT_LENGTH,
  getNow,
  resolveStudent,
  getShell,
  getDashboard,
  getCourses,
  getCourseDetails,
  getTasks,
  getTaskDetails,
  getSubmitPage,
  submitAssignment,
  getSubmissionHistory,
  getCalendar,
  getNotifications,
  openNotification,
  markAllNotificationsRead,
  getProfile,
  updateSettings,
  getAttachmentFile,
  getSubmissionFile,
};
