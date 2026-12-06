'use strict';
/**
 * services/studentFormat.js
 * Pure formatting helpers for the Student module (no I/O, no state).
 * Output strings match the prototype: "18 Nov, 11:59 PM", "18 Nov 2026", "NOV" / "18", ...
 */

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const MONTHS_LONG = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

const pad2 = (n) => String(n).padStart(2, '0');

function toDate(value) {
  return value instanceof Date ? value : new Date(value);
}

function startOfDay(value) {
  const d = toDate(value);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate());
}

/** Whole calendar days from `from` to `to` (negative when `to` is earlier). */
function daysBetween(from, to) {
  const ms = startOfDay(to).getTime() - startOfDay(from).getTime();
  return Math.round(ms / 86400000);
}

const dayNum = (v) => pad2(toDate(v).getDate());
const monthShort = (v) => MONTHS[toDate(v).getMonth()];
const monthUpper = (v) => MONTHS[toDate(v).getMonth()].toUpperCase();

/** "11:59 PM" */
function formatTime(v) {
  const d = toDate(v);
  const h = d.getHours();
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${pad2(h12)}:${pad2(d.getMinutes())} ${h >= 12 ? 'PM' : 'AM'}`;
}

/** "18 Nov" */
const formatDate = (v) => `${dayNum(v)} ${monthShort(v)}`;
/** "18 Nov 2026" */
const formatDateLong = (v) => `${formatDate(v)} ${toDate(v).getFullYear()}`;
/** "18 Nov, 11:59 PM" */
const formatDateTime = (v) => `${formatDate(v)}, ${formatTime(v)}`;
/** "18 Nov 2026, 11:59 PM" */
const formatDateTimeLong = (v) => `${formatDateLong(v)}, ${formatTime(v)}`;

/** "November 2026" */
const formatMonthYear = (year, monthIndex) => `${MONTHS_LONG[monthIndex]} ${year}`;

/** 240 KB / 1.8 MB */
function formatBytes(bytes) {
  const n = Number(bytes) || 0;
  if (n < 1024 * 1024) return `${Math.max(1, Math.round(n / 1024))} KB`;
  return `${(n / (1024 * 1024)).toFixed(1)} MB`;
}

/** "5 days left" / "1 day left" / "Due today" / "Closed" */
function timeLeftLabel(deadline, now) {
  if (toDate(deadline) < toDate(now)) return 'Closed';
  const diff = daysBetween(now, deadline);
  if (diff <= 0) return 'Due today';
  return `${diff} ${diff === 1 ? 'day' : 'days'} left`;
}

/** "5 days" / "1 day" / "Due today" / "Closed" (used in the Submit screen). */
function timeLeftShort(deadline, now) {
  if (toDate(deadline) < toDate(now)) return 'Closed';
  const diff = daysBetween(now, deadline);
  if (diff <= 0) return 'Due today';
  return `${diff} ${diff === 1 ? 'day' : 'days'}`;
}

/** "Today" / "Yesterday" / "3 days ago" / "08 Nov" */
function relativeDay(value, now) {
  const diff = daysBetween(value, now);
  if (diff <= 0) return 'Today';
  if (diff === 1) return 'Yesterday';
  if (diff <= 4) return `${diff} days ago`;
  return formatDate(value);
}

/** "2 months ago" (coarse, used for "Password last changed"). */
function timeAgoCoarse(value, now) {
  const from = toDate(value);
  const to = toDate(now);
  const months = (to.getFullYear() - from.getFullYear()) * 12 + (to.getMonth() - from.getMonth());
  if (months >= 12) {
    const years = Math.floor(months / 12);
    return `${years} year${years > 1 ? 's' : ''} ago`;
  }
  if (months >= 1) return `${months} month${months > 1 ? 's' : ''} ago`;
  const days = Math.max(0, daysBetween(from, to));
  if (days === 0) return 'Today';
  return `${days} day${days > 1 ? 's' : ''} ago`;
}

function initials(name) {
  return String(name || '')
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((p) => p[0].toUpperCase())
    .join('');
}

const pluralize = (n, singular, plural) => `${n} ${n === 1 ? singular : plural || `${singular}s`}`;

module.exports = {
  MONTHS,
  pad2,
  startOfDay,
  daysBetween,
  dayNum,
  monthShort,
  monthUpper,
  formatTime,
  formatDate,
  formatDateLong,
  formatDateTime,
  formatDateTimeLong,
  formatMonthYear,
  formatBytes,
  timeLeftLabel,
  timeLeftShort,
  relativeDay,
  timeAgoCoarse,
  initials,
  pluralize,
};
