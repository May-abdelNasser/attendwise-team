'use strict';
/**
 * dev/studentStandalone.js  (DEV ONLY)
 * Runs ONLY the Student module with a fake login so you can test it before the other modules and
 * the shared server exist.   Start:  node dev/studentStandalone.js   ->  http://localhost:3000
 *
 * It does not replace server.js and must not be used in production.
 */

process.env.STUDENT_STANDALONE = 'true';

const path = require('path');
const express = require('express');
const session = require('express-session');

const root = path.join(__dirname, '..');
const app = express();

app.set('view engine', 'ejs');
app.set('views', path.join(root, 'views'));
app.use(express.static(path.join(root, 'public')));
app.use(session({ secret: 'student-standalone-dev-only', resave: false, saveUninitialized: false }));

const FAKE_USERS = {
  student: { id: 'stu-001', name: 'Omar Hassan', email: 'omar.hassan@university.edu', role: 'student' },
  student2: { id: 'stu-002', name: 'Youssef Hassan', email: 'youssef.hassan@university.edu', role: 'student' },
  doctor: { id: 'doc-001', name: 'Dr. Hoda Abdelrahman', email: 'hoda@university.edu', role: 'doctor' },
};

app.get('/', (req, res) => res.redirect('/dev-login'));

app.get('/dev-login', (req, res) => {
  res.send(
    '<h3>Student module - standalone dev login</h3>' +
      '<p><a href="/dev-login/student">Log in as Student: Omar Hassan</a></p>' +
      '<p><a href="/dev-login/student2">Log in as Student: Youssef Hassan (fewer courses)</a></p>' +
      '<p><a href="/dev-login/doctor">Log in as Doctor (must get 403 on /student)</a></p>'
  );
});

app.get('/dev-login/:who', (req, res) => {
  const user = FAKE_USERS[req.params.who];
  if (!user) return res.redirect('/dev-login');
  req.session.user = user;
  return res.redirect('/student/dashboard');
});

app.get('/logout', (req, res) => req.session.destroy(() => res.redirect('/dev-login')));

app.use('/student', require('../routes/student'));

const port = process.env.PORT || 3000;
app.listen(port, () => console.log(`Student module (standalone) on http://localhost:${port}`));
