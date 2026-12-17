// Buttons next to a Super Admin secret field: `data-generate-secret` fills it with a
// random token (saved only with the form) and `data-copy-input` copies what it holds.
const TOKEN_BYTES = 24;

export const generateToken = () => {
  const bytes = new Uint8Array(TOKEN_BYTES);
  window.crypto.getRandomValues(bytes);
  return Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
};

const generateInto = button => {
  const input = document.getElementById(button.dataset.generateSecret);
  if (!input) return;
  input.value = generateToken();
  input.dispatchEvent(new Event('input', { bubbles: true }));
  document
    .querySelector(`[data-generated-note="${input.id}"]`)
    ?.classList.remove('hidden');
};

const copyFrom = button => {
  const input = document.getElementById(button.dataset.copyInput);
  if (!input || !input.value || button.disabled) return Promise.resolve();
  const label = button.textContent;
  return navigator.clipboard.writeText(input.value).then(() => {
    button.disabled = true;
    button.textContent = button.dataset.copiedLabel || label;
    setTimeout(() => {
      button.textContent = label;
      button.disabled = false;
    }, 1500);
  });
};

export const handleSecretFieldAction = event => {
  const generateButton = event.target.closest('[data-generate-secret]');
  if (generateButton) {
    generateInto(generateButton);
    return null;
  }
  const copyButton = event.target.closest('[data-copy-input]');
  return copyButton ? copyFrom(copyButton) : null;
};

export const initializeSecretFieldActions = () => {
  document.addEventListener('click', handleSecretFieldAction);
};
