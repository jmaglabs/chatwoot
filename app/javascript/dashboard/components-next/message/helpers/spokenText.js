// The AI writes its spoken replies with Markdown; the transcript shows only the words.
export const spokenText = content =>
  (content || '')
    .replace(/^[ \t]*(?:#{1,6}|>)[ \t]+/gm, '')
    .replace(/(\*\*|__|~~)(?=\S)(.+?)\1/g, '$2')
    .replace(
      /(^|[^\p{L}\p{N}*_~`])([*_~`])(?=\S)([^\n]*?\S)\2(?![\p{L}\p{N}*_~`])/gmu,
      '$1$3'
    )
    .trim();
