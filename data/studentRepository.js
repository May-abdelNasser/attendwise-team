'use strict';
/**
 * data/studentRepository.js
 * DATA-ACCESS LAYER for the Student module.
 *
 * This is the ONLY file that touches the mock data. When the team database is ready,
 * re-implement the functions below against it and keep the same names, arguments and
 * return shapes. services/studentService.js (all business rules) does not change.
 *
 * Rules kept on purpose:
 *  - every function is async (a real database call will be async too)
 *  - every function returns copies, never references into the mock arrays
 *  - no business logic here (no statuses, no deadlines, no formatting)
 */

const mock = require('./mock/studentMock');

const clone = (value) => (value === undefined || value === null ? value : structuredClone(value));
let sequence = 1000;
const nextId = (prefix) => `${prefix}-${++sequence}`;

/* ---------- students ---------- */

async function findStudentById(id) {
  return clone(mock.students.find((s) => s.id === String(id))) || null;
}

async function findStudentByEmail(email) {
  const wanted = String(email || '').trim().toLowerCase();
  if (!wanted) return null;
  return clone(mock.students.find((s) => s.email.toLowerCase() === wanted)) || null;
}

/** Demo fallback so the module works with any session user. Remove when a DB exists. */
async function getDefaultStudent() {
  return clone(mock.students[0]);
}

/* ---------- courses & enrollments ---------- */

async function listEnrollments(studentId) {
  return clone(mock.enrollments.filter((e) => e.studentId === studentId));
}

async function listCoursesByIds(courseIds) {
  return clone(mock.courses.filter((c) => courseIds.includes(c.id)));
}

async function getCourse(courseId) {
  return clone(mock.courses.find((c) => c.id === courseId)) || null;
}

/* ---------- tasks ---------- */

async function listTasksByCourseIds(courseIds) {
  return clone(mock.tasks.filter((t) => courseIds.includes(t.courseId)));
}

async function getTask(taskId) {
  return clone(mock.tasks.find((t) => t.id === taskId)) || null;
}

/* ---------- submissions ---------- */

async function listSubmissions(studentId) {
  return clone(mock.submissions.filter((s) => s.studentId === studentId));
}

async function getSubmission(studentId, taskId) {
  return clone(mock.submissions.find((s) => s.studentId === studentId && s.taskId === taskId)) || null;
}

/**
 * Insert or replace the student's submission for a task (one submission per task).
 * Returns { saved, previous } so the caller can delete the replaced file from disk.
 */
async function saveSubmission(record) {
  const index = mock.submissions.findIndex(
    (s) => s.studentId === record.studentId && s.taskId === record.taskId
  );
  const previous = index >= 0 ? clone(mock.submissions[index]) : null;
  const saved = { id: previous ? previous.id : nextId('sub'), ...record };
  if (index >= 0) mock.submissions[index] = saved;
  else mock.submissions.push(saved);
  return { saved: clone(saved), previous };
}

/* ---------- notifications ---------- */

async function listNotifications(studentId) {
  return clone(
    mock.notifications
      .filter((n) => n.studentId === studentId)
      .sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt))
  );
}

async function getNotification(studentId, notificationId) {
  return clone(mock.notifications.find((n) => n.studentId === studentId && n.id === notificationId)) || null;
}

async function addNotification(notification) {
  const saved = { id: nextId('ntf'), read: false, ...notification };
  mock.notifications.push(saved);
  return clone(saved);
}

async function markNotificationRead(studentId, notificationId) {
  const found = mock.notifications.find((n) => n.studentId === studentId && n.id === notificationId);
  if (found) found.read = true;
  return Boolean(found);
}

async function markAllNotificationsRead(studentId) {
  let changed = 0;
  mock.notifications.forEach((n) => {
    if (n.studentId === studentId && !n.read) {
      n.read = true;
      changed += 1;
    }
  });
  return changed;
}

/* ---------- reminder settings ---------- */

async function getSettings(studentId) {
  const found = mock.settings.find((s) => s.studentId === studentId);
  return clone(found) || { studentId, deadlineReminders: true, newTaskAlerts: true, emailNotifications: false };
}

async function updateSettings(studentId, patch) {
  let found = mock.settings.find((s) => s.studentId === studentId);
  if (!found) {
    found = { studentId, deadlineReminders: true, newTaskAlerts: true, emailNotifications: false };
    mock.settings.push(found);
  }
  Object.assign(found, patch);
  return clone(found);
}

/* ---------- misc ---------- */

async function getTerm() {
  return mock.term;
}

function getReferenceNow() {
  return mock.referenceNow;
}

module.exports = {
  findStudentById,
  findStudentByEmail,
  getDefaultStudent,
  listEnrollments,
  listCoursesByIds,
  getCourse,
  listTasksByCourseIds,
  getTask,
  listSubmissions,
  getSubmission,
  saveSubmission,
  listNotifications,
  getNotification,
  addNotification,
  markNotificationRead,
  markAllNotificationsRead,
  getSettings,
  updateSettings,
  getTerm,
  getReferenceNow,
};
