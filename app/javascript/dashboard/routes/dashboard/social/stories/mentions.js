// "@ana, @bia" as it is typed, and the names as the API keeps them.
export const namesIn = text =>
  text
    .split(/[\s,;]+/)
    .map(name => name.replace(/^@/, ''))
    .filter(Boolean);

export const mentionsText = names => names.map(name => `@${name}`).join(', ');
