import { generateToken, handleSecretFieldAction } from './secretFieldActions';

const click = element => handleSecretFieldAction({ target: element });

describe('Super Admin secret field actions', () => {
  beforeEach(() => {
    document.body.innerHTML = `
      <input id="token" type="password" value="">
      <button type="button" data-generate-secret="token">Generate</button>
      <button type="button" data-copy-input="token" data-copied-label="Copied">Copy</button>
      <p class="hidden" data-generated-note="token">Save</p>`;
    Object.assign(navigator, {
      clipboard: { writeText: vi.fn().mockResolvedValue() },
    });
  });

  it('generates a long random hex token', () => {
    const first = generateToken();
    expect(first).toMatch(/^[0-9a-f]{48}$/);
    expect(generateToken()).not.toBe(first);
  });

  it('fills the field, keeps it masked and shows the save note', () => {
    click(document.querySelector('[data-generate-secret]'));
    const input = document.getElementById('token');

    expect(input.value).toMatch(/^[0-9a-f]{48}$/);
    expect(input.type).toBe('password');
    expect(
      document
        .querySelector('[data-generated-note]')
        .classList.contains('hidden')
    ).toBe(false);
  });

  it('copies the field value', async () => {
    document.getElementById('token').value = 'fake-token-for-test-0001';
    const button = document.querySelector('[data-copy-input]');
    await click(button);

    expect(navigator.clipboard.writeText).toHaveBeenCalledWith(
      'fake-token-for-test-0001'
    );
    expect(button.textContent).toBe('Copied');
  });

  it('copies nothing when the field is empty', async () => {
    await click(document.querySelector('[data-copy-input]'));
    expect(navigator.clipboard.writeText).not.toHaveBeenCalled();
  });
});
