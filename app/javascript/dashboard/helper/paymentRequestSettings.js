// What an account chose for "Solicitar pagamento" (settings.payment_request).
// Same rules as PaymentRequests::Settings on the server: an empty text means the
// default one and a method is on until somebody turns it off.
export const PAYMENT_METHODS = ['pix', 'boleto', 'link'];
export const LABEL_MAX = 40;
export const MESSAGE_MAX = 600;
// Where the description of the charge goes in the message text.
export const DESCRIPTION_TOKEN = '{descricao}';

// The customer always gets the text in Portuguese, whatever the language of the
// dashboard: payment_requests.message.sentence of config/locales/pt_BR.yml.
export const DEFAULT_MESSAGE = `Esta solicitação de pagamento refere-se à: ${DESCRIPTION_TOKEN}. Caso necessite de suporte ou identifique alguma divergência, entre em contato antes de efetuar o pagamento.`;

const clean = value => String(value ?? '').trim();

export const enabledPaymentMethods = settings =>
  PAYMENT_METHODS.filter(
    method => settings?.payment_request?.[`${method}_enabled`] !== false
  );

export const paymentButtonLabel = settings =>
  clean(settings?.payment_request?.button_label);

// The message split at each description, so the card can highlight it.
export const splitPaymentMessage = message =>
  clean(message).split(DESCRIPTION_TOKEN);

export const settingsToForm = settings => {
  const saved = settings?.payment_request || {};
  const enabled = enabledPaymentMethods(settings);
  return {
    buttonLabel: clean(saved.button_label),
    message: clean(saved.message) || DEFAULT_MESSAGE,
    methods: Object.fromEntries(
      PAYMENT_METHODS.map(method => [
        method,
        {
          enabled: enabled.includes(method),
          label: clean(saved[`${method}_label`]),
        },
      ])
    ),
  };
};

export const formToSettings = form => {
  const message = clean(form.message);
  const payload = {
    button_label: clean(form.buttonLabel) || null,
    message: message && message !== DEFAULT_MESSAGE ? message : null,
  };
  PAYMENT_METHODS.forEach(method => {
    payload[`${method}_label`] = clean(form.methods[method].label) || null;
    payload[`${method}_enabled`] = form.methods[method].enabled;
  });
  return payload;
};

// Key under PAYMENT_REQUEST.SETTINGS.ERRORS, or null.
export const messageError = message => {
  const text = clean(message);
  if (!text) return null;
  if (text.length > MESSAGE_MAX) return 'MESSAGE_TOO_LONG';
  return text.includes(DESCRIPTION_TOKEN) ? null : 'MESSAGE_TOKEN';
};
