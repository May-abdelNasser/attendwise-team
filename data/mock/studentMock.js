'use strict';
/**
 * data/mock/studentMock.js
 * RAW mock data for the Student module. No logic here.
 *
 * - Date strings have no time zone on purpose: they are read as server-local time.
 * - `referenceNow` is the "current moment" used by the demo so the screens match the
 *   prototype (13 Nov 2026). Override with the STUDENT_NOW env var (ISO string) or set
 *   STUDENT_NOW=real to use the real clock.
 * - The shapes below are deliberately plain. When the team database exists, only
 *   data/studentRepository.js has to change; nothing in this file is imported elsewhere.
 */

const referenceNow = '2026-11-13T10:00:00';
const term = 'Fall 2026';

const students = [
  {
    id: 'stu-001',
    studentCode: '20230121',
    name: 'Omar Hassan',
    email: 'omar.hassan@university.edu',
    faculty: 'Computer Science',
    year: 3,
    section: 'Section A',
    passwordChangedAt: '2026-09-10T09:00:00',
  },
  {
    id: 'stu-002',
    studentCode: '20230412',
    name: 'Youssef Hassan',
    email: 'youssef.hassan@university.edu',
    faculty: 'Computer Science',
    year: 3,
    section: 'Section A',
    passwordChangedAt: '2026-08-02T09:00:00',
  },
];

const courses = [
  { id: 'cs201', code: 'CS201', name: 'Data Structures', doctor: 'Dr. Hoda Abdelrahman', ta: 'Mariam Soliman' },
  { id: 'cs305', code: 'CS305', name: 'Databases', doctor: 'Dr. Tarek El-Sayed', ta: 'Karim Nabil' },
  { id: 'cs310', code: 'CS310', name: 'Computer Networks', doctor: 'Dr. Mona Gamal', ta: 'Mariam Soliman' },
  { id: 'cs330', code: 'CS330', name: 'Operating Systems', doctor: 'Dr. Khaled Ibrahim', ta: 'Salma Adel' },
  { id: 'cs350', code: 'CS350', name: 'Software Engineering', doctor: 'Dr. Dina Mostafa', ta: 'Karim Nabil' },
  { id: 'ma210', code: 'MA210', name: 'Discrete Mathematics', doctor: 'Dr. Samir Fouad', ta: 'Salma Adel' },
];

/** Which student is enrolled in which course/section. */
const enrollments = [
  { studentId: 'stu-001', courseId: 'cs201', section: 'Section A' },
  { studentId: 'stu-001', courseId: 'cs305', section: 'Section A' },
  { studentId: 'stu-001', courseId: 'cs310', section: 'Section A' },
  { studentId: 'stu-001', courseId: 'cs330', section: 'Section A' },
  { studentId: 'stu-001', courseId: 'cs350', section: 'Section A' },
  { studentId: 'stu-001', courseId: 'ma210', section: 'Section A' },
  { studentId: 'stu-002', courseId: 'cs201', section: 'Section A' },
  { studentId: 'stu-002', courseId: 'cs305', section: 'Section A' },
];

const DS_BRIEF_DESCRIPTION =
  'Implement a binary search tree supporting insert, search and delete operations in Java or Python. ' +
  'Include a short report (1\u20132 pages) explaining the time complexity of each operation. ' +
  'Submit a single ZIP file containing your source code and the report.';

const std = { allowedTypes: ['zip', 'pdf'], maxSizeMB: 25, sections: ['Section A'] };

/** Tasks are created by Doctors/TAs (other modules). Students only read them. */
const tasks = [
  {
    id: 'task-001', courseId: 'cs201', title: 'Assignment 3: Binary Search Trees', kind: 'Individual',
    description: DS_BRIEF_DESCRIPTION,
    postedAt: '2026-11-04T09:00:00', deadline: '2026-11-18T23:59:00', createdBy: 'Mariam Soliman', ...std,
    attachments: [{ id: 'att-001', name: 'BST_Assignment_Brief.pdf', type: 'PDF', sizeBytes: 245760, addedBy: 'Mariam Soliman' }],
  },
  {
    id: 'task-002', courseId: 'cs201', title: 'Lab 5: Hash Tables', kind: 'Individual',
    description: 'Build a hash table with separate chaining and measure lookup time for 10,000 keys. Submit your code and a one-page summary as a ZIP or PDF.',
    postedAt: '2026-11-12T10:00:00', deadline: '2026-11-30T23:59:00', createdBy: 'Mariam Soliman', ...std,
    attachments: [],
  },
  {
    id: 'task-003', courseId: 'cs201', title: 'Assignment 2: Linked Lists', kind: 'Individual',
    description: 'Implement singly and doubly linked lists with insert, delete and reverse operations. Submit a single ZIP file.',
    postedAt: '2026-10-22T09:00:00', deadline: '2026-11-04T23:59:00', createdBy: 'Mariam Soliman', ...std,
    attachments: [],
  },
  {
    id: 'task-004', courseId: 'cs201', title: 'Lab 2: Stacks and Queues', kind: 'Individual',
    description: 'Implement a stack and a queue using arrays, then use them to evaluate postfix expressions.',
    postedAt: '2026-10-10T09:00:00', deadline: '2026-10-20T23:59:00', createdBy: 'Mariam Soliman', ...std,
    attachments: [],
  },
  {
    id: 'task-005', courseId: 'cs305', title: 'Lab 4: SQL Joins', kind: 'Individual',
    description: 'Answer the ten query exercises on joins using the university sample database. Submit your queries as a PDF.',
    postedAt: '2026-11-05T09:00:00', deadline: '2026-11-22T23:59:00', createdBy: 'Karim Nabil', ...std,
    attachments: [{ id: 'att-002', name: 'Lab4_Sample_Database.pdf', type: 'PDF', sizeBytes: 184320, addedBy: 'Karim Nabil' }],
  },
  {
    id: 'task-006', courseId: 'cs305', title: 'Assignment 1: ER Diagrams', kind: 'Individual',
    description: 'Design an ER diagram for a library management system and export it as a PDF.',
    postedAt: '2026-10-12T09:00:00', deadline: '2026-10-28T23:59:00', createdBy: 'Karim Nabil', ...std,
    attachments: [],
  },
  {
    id: 'task-007', courseId: 'cs310', title: 'Assignment 2: Subnetting', kind: 'Individual',
    description: 'Divide the given network into subnets for the listed departments and document the addressing plan.',
    postedAt: '2026-11-06T09:00:00', deadline: '2026-11-25T23:59:00', createdBy: 'Mariam Soliman', ...std,
    attachments: [{ id: 'att-003', name: 'Subnetting_Requirements.pdf', type: 'PDF', sizeBytes: 131072, addedBy: 'Mariam Soliman' }],
  },
  {
    id: 'task-008', courseId: 'cs310', title: 'Lab 1: Packet Tracer', kind: 'Individual',
    description: 'Build the two-router topology in Packet Tracer and submit a screenshot of the working ping test.',
    postedAt: '2026-10-05T09:00:00', deadline: '2026-10-15T23:59:00', createdBy: 'Mariam Soliman', ...std,
    attachments: [],
  },
  {
    id: 'task-009', courseId: 'cs330', title: 'Lab 3: Process Scheduling', kind: 'Individual',
    description: 'Simulate FCFS, SJF and Round Robin scheduling and compare average waiting times.',
    postedAt: '2026-10-25T09:00:00', deadline: '2026-11-08T23:59:00', createdBy: 'Salma Adel', ...std,
    attachments: [],
  },
  {
    id: 'task-010', courseId: 'cs350', title: 'Project Proposal', kind: 'Group',
    description: 'Submit a two-page proposal describing your group project, team roles and the planned milestones.',
    postedAt: '2026-11-09T09:00:00', deadline: '2026-12-02T23:59:00', createdBy: 'Karim Nabil', ...std,
    attachments: [],
  },
  {
    id: 'task-011', courseId: 'ma210', title: 'Problem Set 2: Graph Theory', kind: 'Individual',
    description: 'Solve the eight graph theory problems. Handwritten solutions are fine if scanned into a single PDF.',
    postedAt: '2026-11-03T09:00:00', deadline: '2026-12-10T23:59:00', createdBy: 'Salma Adel', ...std,
    attachments: [],
  },
];

/**
 * `storedName` is the file name inside uploads/student-submissions/.
 * Seed submissions have storedName = null (no real file on disk): downloads of those
 * return a small generated placeholder so the Download button still works in the demo.
 */
const submissions = [
  { id: 'sub-001', taskId: 'task-003', studentId: 'stu-001', fileName: 'linked_lists_omar.zip', storedName: null, sizeBytes: 1258291, comment: '', submittedAt: '2026-11-03T18:45:00' },
  { id: 'sub-002', taskId: 'task-004', studentId: 'stu-001', fileName: 'stacks_queues_omar.zip', storedName: null, sizeBytes: 921600, comment: '', submittedAt: '2026-10-19T16:30:00' },
  { id: 'sub-003', taskId: 'task-005', studentId: 'stu-001', fileName: 'lab4_sql_omar.pdf', storedName: null, sizeBytes: 430080, comment: 'All ten queries are included.', submittedAt: '2026-11-10T21:12:00' },
  { id: 'sub-004', taskId: 'task-006', studentId: 'stu-001', fileName: 'er_diagram_omar.pdf', storedName: null, sizeBytes: 624640, comment: '', submittedAt: '2026-10-27T23:20:00' },
  { id: 'sub-005', taskId: 'task-008', studentId: 'stu-001', fileName: 'lab1_packet_tracer_omar.pdf', storedName: null, sizeBytes: 542720, comment: '', submittedAt: '2026-10-14T20:05:00' },
  { id: 'sub-006', taskId: 'task-011', studentId: 'stu-001', fileName: 'problem_set2_omar.pdf', storedName: null, sizeBytes: 389120, comment: 'Scanned handwritten solutions.', submittedAt: '2026-11-11T15:15:00' },
];

/** type: reminder | task | submission | closed. `read` drives the blue dot. */
const notifications = [
  { id: 'ntf-001', studentId: 'stu-001', type: 'reminder', title: 'Assignment 3 is due in 5 days', subtitle: 'Data Structures \u00b7 Deadline 18 Nov, 11:59 PM', courseId: 'cs201', taskId: 'task-001', createdAt: '2026-11-13T08:00:00', read: false },
  { id: 'ntf-002', studentId: 'stu-001', type: 'task', title: 'New task: Lab 5: Hash Tables', subtitle: 'Data Structures \u00b7 Posted by Mariam Soliman', courseId: 'cs201', taskId: 'task-002', createdAt: '2026-11-12T10:00:00', read: false },
  { id: 'ntf-003', studentId: 'stu-001', type: 'reminder', title: 'Reminder: Assignment 2: Subnetting due 25 Nov', subtitle: 'Computer Networks \u00b7 12 days left', courseId: 'cs310', taskId: 'task-007', createdAt: '2026-11-12T09:00:00', read: false },
  { id: 'ntf-004', studentId: 'stu-001', type: 'submission', title: 'Your submission for Lab 4 was received', subtitle: 'Databases \u00b7 10 Nov, 09:12 PM', courseId: 'cs305', taskId: 'task-005', createdAt: '2026-11-10T21:12:00', read: true },
  { id: 'ntf-005', studentId: 'stu-001', type: 'closed', title: 'Lab 3: Process Scheduling is now closed', subtitle: 'Operating Systems \u00b7 No submission was received', courseId: 'cs330', taskId: 'task-009', createdAt: '2026-11-08T23:59:00', read: true },
];

/** Reminder settings (the three toggles on the Profile screen). */
const settings = [
  { studentId: 'stu-001', deadlineReminders: true, newTaskAlerts: true, emailNotifications: false },
  { studentId: 'stu-002', deadlineReminders: true, newTaskAlerts: true, emailNotifications: false },
];

module.exports = {
  referenceNow,
  term,
  students,
  courses,
  enrollments,
  tasks,
  submissions,
  notifications,
  settings,
};
