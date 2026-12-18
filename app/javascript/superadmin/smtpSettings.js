// Super Admin > Settings > System email. The test form sends what is on the screen (it
// copies the fields of the settings form) and shows the answer without leaving the page.
const TONES = {
  true: ['border-n-teal-6', 'bg-n-teal-3', 'text-n-teal-12'],
  false: ['border-n-ruby-6', 'bg-n-ruby-2', 'text-n-ruby-12'],
};
// The server stops a test at 12 seconds.
const REQUEST_TIMEOUT = 20000;

const showResult = (form, { ok, message, detail }) => {
  const box = form.querySelector('[data-smtp-test-box]');
  box.classList.remove('hidden', ...TONES.true, ...TONES.false);
  box.classList.add(...TONES[Boolean(ok)]);
  box.dataset.ok = String(Boolean(ok));
  // `textContent`: part of this text comes from the server being tested.
  box.querySelector('[data-smtp-test-message]').textContent = message;
  box.querySelector('[data-smtp-test-detail]').textContent = detail || '';
};

export const testPayload = (form, source) => {
  const payload = new FormData(form);
  payload.set('source', source);
  const settings = document.getElementById(form.dataset.smtpTest);
  if (source === 'stack' || !settings) return payload;

  new FormData(settings).forEach((value, name) => {
    if (name.startsWith('smtp[')) payload.append(name, value);
  });
  return payload;
};

const sendTest = async (form, button) => {
  const buttons = [...form.querySelectorAll('button')];
  if (buttons.some(({ disabled }) => disabled)) return;

  const payload = testPayload(form, button?.value || 'screen');
  const label = button?.textContent;
  buttons.forEach(item => {
    item.disabled = true;
  });
  if (button) button.textContent = form.dataset.pendingText;
  form.querySelector('[data-smtp-test-box]').classList.add('hidden');

  try {
    const response = await fetch(form.action, {
      method: 'POST',
      body: payload,
      headers: { Accept: 'application/json' },
      signal: AbortSignal.timeout(REQUEST_TIMEOUT),
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    showResult(form, await response.json());
  } catch {
    showResult(form, { ok: false, message: form.dataset.failedText });
  } finally {
    buttons.forEach(item => {
      item.disabled = false;
    });
    if (button) button.textContent = label;
  }
};

const initializeLoginFields = () => {
  const authentication = document.querySelector('[data-smtp-authentication]');
  if (!authentication) return;

  const toggle = () =>
    document.querySelectorAll('[data-smtp-login]').forEach(row => {
      row.classList.toggle('hidden', authentication.value === 'none');
    });
  authentication.addEventListener('change', toggle);
  toggle();
};

export const initializeSmtpSettings = () => {
  initializeLoginFields();
  const form = document.querySelector('[data-smtp-test]');
  form?.addEventListener('submit', event => {
    event.preventDefault();
    return sendTest(form, event.submitter);
  });
};
