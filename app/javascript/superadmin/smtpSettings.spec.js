import { initializeSmtpSettings, testPayload } from './smtpSettings';

const render = () => {
  document.body.innerHTML = `
    <form id="smtp-settings-form">
      <input name="_method" value="patch">
      <input name="smtp[address]" value="mail.example.com">
      <select name="smtp[authentication]" data-smtp-authentication>
        <option value="plain">Plain</option>
        <option value="none">None</option>
      </select>
      <div data-smtp-login><input name="smtp[password]" value="typed"></div>
    </form>
    <form action="http://localhost/test" data-smtp-test="smtp-settings-form"
      data-pending-text="Sending" data-failed-text="Try again">
      <input name="recipient" value="ana@example.com">
      <button type="submit" value="screen">Test</button>
      <button type="submit" value="stack">Test the stack</button>
      <div class="hidden" data-smtp-test-box>
        <p data-smtp-test-message></p>
        <p data-smtp-test-detail></p>
      </div>
    </form>`;
  initializeSmtpSettings();
  const form = document.querySelector('[data-smtp-test]');
  return {
    form,
    box: form.querySelector('[data-smtp-test-box]'),
    buttons: [...form.querySelectorAll('button')],
  };
};

const submit = (form, submitter) =>
  form.dispatchEvent(
    Object.assign(new Event('submit', { cancelable: true }), { submitter })
  );

describe('SMTP settings', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('hides the login fields when the server has no login', () => {
    render();
    const select = document.querySelector('[data-smtp-authentication]');
    const login = document.querySelector('[data-smtp-login]');

    expect(login.classList.contains('hidden')).toBe(false);
    select.value = 'none';
    select.dispatchEvent(new Event('change'));
    expect(login.classList.contains('hidden')).toBe(true);
  });

  it('sends the values on the screen, and none of them when testing the stack', () => {
    const { form } = render();

    expect(Object.fromEntries(testPayload(form, 'screen'))).toEqual({
      recipient: 'ana@example.com',
      source: 'screen',
      'smtp[address]': 'mail.example.com',
      'smtp[authentication]': 'plain',
      'smtp[password]': 'typed',
    });
    expect(Object.fromEntries(testPayload(form, 'stack'))).toEqual({
      recipient: 'ana@example.com',
      source: 'stack',
    });
  });

  it('shows the answer as text and blocks a second click while it waits', async () => {
    const { form, box, buttons } = render();
    let answer;
    const fetch = vi.fn(
      () =>
        new Promise(resolve => {
          answer = resolve;
        })
    );
    vi.stubGlobal('fetch', fetch);

    submit(form, buttons[0]);
    submit(form, buttons[0]);
    expect(fetch).toHaveBeenCalledTimes(1);
    expect(buttons[0].textContent).toBe('Sending');
    expect(buttons.every(({ disabled }) => disabled)).toBe(true);

    const detail = '<img src=x onerror=alert(1)>';
    answer({
      ok: true,
      json: async () => ({ ok: false, message: 'Login refused', detail }),
    });
    await vi.waitFor(() => expect(box.dataset.ok).toBe('false'));
    expect(box.classList.contains('hidden')).toBe(false);
    expect(box.querySelector('img')).toBeNull();
    expect(box.textContent).toContain(detail);
    await vi.waitFor(() => expect(buttons[0].textContent).toBe('Test'));
    expect(buttons.some(({ disabled }) => disabled)).toBe(false);
  });

  it('says to try again when the request itself fails', async () => {
    const { form, box, buttons } = render();
    vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new Error('offline')));

    submit(form, buttons[1]);
    await vi.waitFor(() => expect(box.textContent).toContain('Try again'));
    expect(box.dataset.ok).toBe('false');
  });
});
