'use strict';
/**
 * middleware/studentUpload.js
 * Multer configuration for student submissions (module-specific, does not touch shared uploads).
 * Files go to uploads/student-submissions/ with a random name; the original name is kept in the
 * (mock) submission record and used for downloads.
 *
 * Per-task rules (allowed types, size) are enforced again in services/studentService.js.
 * Upload problems never throw: they are stored in req.uploadError and shown to the student.
 */

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const multer = require('multer');
const { UPLOAD_DIR, MAX_UPLOAD_BYTES } = require('../services/studentService');

fs.mkdirSync(UPLOAD_DIR, { recursive: true });

const SAFE_EXTENSIONS = ['.zip', '.pdf', '.docx'];

const storage = multer.diskStorage({
  destination: (req, file, cb) => cb(null, UPLOAD_DIR),
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname).toLowerCase();
    const safeExt = SAFE_EXTENSIONS.includes(ext) ? ext : '';
    cb(null, `${Date.now()}-${crypto.randomBytes(8).toString('hex')}${safeExt}`);
  },
});

function fileFilter(req, file, cb) {
  const ext = path.extname(file.originalname).toLowerCase();
  if (SAFE_EXTENSIONS.includes(ext)) return cb(null, true);
  const error = new Error('This file type is not accepted. Upload a ZIP or PDF file.');
  error.code = 'UNSUPPORTED_TYPE';
  return cb(error);
}

const upload = multer({
  storage,
  fileFilter,
  limits: { fileSize: MAX_UPLOAD_BYTES, files: 1 },
});

/** Accepts one file in the form field "file". */
function receiveSubmissionFile(req, res, next) {
  upload.single('file')(req, res, (err) => {
    if (!err) return next();
    if (err instanceof multer.MulterError) {
      req.uploadError =
        err.code === 'LIMIT_FILE_SIZE'
          ? `The file is too large. The maximum size is ${Math.round(MAX_UPLOAD_BYTES / 1024 / 1024)} MB.`
          : 'The upload failed. Please choose one file and try again.';
      return next();
    }
    if (err.code === 'UNSUPPORTED_TYPE') {
      req.uploadError = err.message;
      return next();
    }
    return next(err);
  });
}

module.exports = { receiveSubmissionFile };
