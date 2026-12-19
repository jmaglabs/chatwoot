// vue-i18n compiles text messages with `new Function`, which the Content-Security-Policy of this
// page does not allow. Message functions need no compiler.
export const asMessageFunctions = messages =>
  Object.fromEntries(
    Object.entries(messages).map(([key, value]) => [
      key,
      typeof value === 'string'
        ? ({ named }) => value.replace(/\{(\w+)\}/g, (_, name) => named(name))
        : asMessageFunctions(value),
    ])
  );
