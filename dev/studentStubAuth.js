'use strict';
/**
 * dev/studentStubAuth.js  (DEV ONLY - not part of the real application)
 * Stand-in for the shared middleware/auth.js so the Student module can be tested alone.
 * Used only when STUDENT_STANDALONE=true (set automatically by dev/studentStandalone.js).
 */

function requireLogin(req, res, next) {
  if (req.session && req.session.user) return next();
  return res.redirect('/dev-login');
}

function requireRole(...roles) {
  return (req, res, next) => {
    const user = req.session && req.session.user;
    if (!user) return res.redirect('/dev-login');
    if (!roles.includes(user.role)) return res.status(403).send('403 - Forbidden: this area is for the Student role.');
    return next();
  };
}

module.exports = { requireLogin, requireRole };
