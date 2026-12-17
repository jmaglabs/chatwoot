// Chatwoot locales use "pt_BR"; Intl only accepts "pt-BR" and throws on the other form.
export const toIntlLocale = locale => {
  const tag = String(locale || 'en').replace(/_/g, '-');
  try {
    return Intl.getCanonicalLocales(tag)[0];
  } catch {
    return undefined;
  }
};
