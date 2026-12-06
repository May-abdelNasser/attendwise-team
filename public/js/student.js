/* public/js/student.js
   Student module front-end behaviour (plain JavaScript, no framework):
   - clickable rows / cards (data-href)
   - toast messages (server flash + data-toast buttons)
   - Profile reminder toggles (saved with fetch)
   - Submit Assignment: drag & drop, file validation, selected-file row, double-submit guard */
(function () {
  'use strict';

  /* ---------- toast ---------- */
  var toastTimer = null;
  function showToast(message, type) {
    var old = document.querySelector('.toast');
    if (old) old.remove();
    var el = document.createElement('div');
    el.className = 'toast' + (type ? ' ' + type : '');
    el.setAttribute('role', type === 'error' ? 'alert' : 'status');
    el.textContent = message;
    document.body.appendChild(el);
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.remove(); }, 4500);
  }

  var flash = document.getElementById('flash');
  if (flash) showToast(flash.getAttribute('data-message'), flash.getAttribute('data-type'));

  /* ---------- clickable rows / cards / buttons ---------- */
  document.addEventListener('click', function (e) {
    var toastEl = e.target.closest('[data-toast]');
    if (toastEl) { showToast(toastEl.getAttribute('data-toast')); return; }

    var el = e.target.closest('[data-href]');
    if (!el) return;
    var inner = e.target.closest('a, button, input, textarea, select, label');
    if (inner && inner !== el) return; // real links/buttons inside the row keep their own behaviour
    window.location.href = el.getAttribute('data-href');
  });

  document.addEventListener('keydown', function (e) {
    if (e.key !== 'Enter' && e.key !== ' ') return;
    var el = e.target;
    if (el.matches && el.matches('div[data-href], .dz')) {
      e.preventDefault();
      el.click();
    }
  });

  /* ---------- Profile: reminder toggles ---------- */
  document.querySelectorAll('.tg2[data-setting]').forEach(function (toggle) {
    function flip() {
      var turnOn = toggle.classList.contains('off');
      var body = {};
      body[toggle.getAttribute('data-setting')] = turnOn;
      toggle.classList.toggle('off', !turnOn);
      toggle.setAttribute('aria-checked', String(turnOn));

      fetch('/student/profile/settings', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify(body)
      })
        .then(function (res) { if (!res.ok) throw new Error('save failed'); })
        .catch(function () {
          toggle.classList.toggle('off', turnOn); // put it back
          toggle.setAttribute('aria-checked', String(!turnOn));
          showToast('Could not save your setting. Please try again.', 'error');
        });
    }
    toggle.addEventListener('click', flip);
    toggle.addEventListener('keydown', function (e) {
      if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); flip(); }
    });
  });

  /* ---------- Submit Assignment ---------- */
  var form = document.getElementById('submitForm');
  if (!form) return;

  var input = document.getElementById('fileInput');
  var zone = document.getElementById('dropzone');
  var errorEl = document.getElementById('fileError');
  var noFile = document.getElementById('noFile');
  var selected = document.getElementById('selectedFile');
  var nameEl = document.getElementById('selectedName');
  var metaEl = document.getElementById('selectedMeta');
  var removeLink = document.getElementById('removeFile');
  var submitBtn = document.getElementById('submitBtn');

  var maxBytes = Number(form.getAttribute('data-max-bytes'));
  var maxMb = form.getAttribute('data-max-mb');
  var allowed = form.getAttribute('data-allowed').split(',');
  var allowedLabel = form.getAttribute('data-allowed-label');

  function formatBytes(n) {
    return n < 1048576 ? Math.max(1, Math.round(n / 1024)) + ' KB' : (n / 1048576).toFixed(1) + ' MB';
  }

  function setError(message) {
    errorEl.textContent = message || '';
    errorEl.hidden = !message;
  }

  function clearFile() {
    input.value = '';
    selected.hidden = true;
    noFile.hidden = false;
  }

  function validate(file) {
    var ext = (file.name.split('.').pop() || '').toLowerCase();
    if (allowed.indexOf(ext) === -1) return 'Only ' + allowedLabel + ' files are accepted for this task.';
    if (file.size > maxBytes) return 'The file is too large. The maximum size is ' + maxMb + ' MB.';
    if (file.size === 0) return 'This file is empty. Please choose another file.';
    return '';
  }

  function takeFile(file) {
    if (!file) return;
    var problem = validate(file);
    if (problem) { clearFile(); setError(problem); return; }
    setError('');
    nameEl.textContent = file.name;
    metaEl.textContent = formatBytes(file.size) + ' · Ready to upload';
    noFile.hidden = true;
    selected.hidden = false;
  }

  zone.addEventListener('click', function () { input.click(); });
  input.addEventListener('change', function () { takeFile(input.files[0]); });

  ['dragenter', 'dragover'].forEach(function (type) {
    zone.addEventListener(type, function (e) { e.preventDefault(); zone.style.background = '#EFF4FF'; });
  });
  ['dragleave', 'drop'].forEach(function (type) {
    zone.addEventListener(type, function (e) { e.preventDefault(); zone.style.background = ''; });
  });
  zone.addEventListener('drop', function (e) {
    var files = e.dataTransfer && e.dataTransfer.files;
    if (!files || !files.length) return;
    if (files.length > 1) { clearFile(); setError('Please upload one file only.'); return; }
    try { input.files = files; } catch (err) { /* very old browsers */ }
    takeFile(files[0]);
  });

  removeLink.addEventListener('click', function (e) { e.preventDefault(); clearFile(); setError(''); });

  form.addEventListener('submit', function (e) {
    if (!input.files || !input.files.length) {
      e.preventDefault();
      setError('Please choose a file to upload.');
      return;
    }
    var problem = validate(input.files[0]);
    if (problem) { e.preventDefault(); setError(problem); return; }
    submitBtn.disabled = true;
    submitBtn.textContent = 'Uploading…';
  });
})();
