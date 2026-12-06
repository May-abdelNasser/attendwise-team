'use strict';
/**
 * middleware/studentGuard.js
 * Student-module adapter around the project's SHARED authentication middleware.
 *
 * The Student module never implements login itself. It only asks the shared middleware
 * (middleware/auth.js) two things: "is someone logged in?" and "is the role 'student'?".
 *
 * ASSUMED shared API (change ONLY this file if the real one differs):
 *   const { requireLogin, requireRole } = require('./auth');
 *   requireLogin                 -> (req, res, next) middleware
 *   requireRole('student')       -> (req, res, next) middleware
 *   req.session.user             -> { id, name, email, role: 'student' | 'doctor' | 'ta' | 'admin' }
 *
 * Standalone testing (before the shared auth exists): STUDENT_STANDALONE=true loads a throw-away
 * stub from dev/studentStubAuth.js instead. Never set it in a real deployment.
 */

const auth =
  process.env.STUDENT_STANDALONE === 'true'
    ? require('../dev/studentStubAuth')
    : require('./auth');

const { requireLogin, requireRole } = auth;

if (typeof requireLogin !== 'function' || typeof requireRole !== 'function') {
  throw new Error(
    'studentGuard: middleware/auth.js must export requireLogin(req,res,next) and requireRole(role). ' +
      'Adjust middleware/studentGuard.js to the real names.'
  );
}

module.exports = [requireLogin, requireRole('student')];
