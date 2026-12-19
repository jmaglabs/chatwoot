import hljs from 'highlight.js/lib/core';
import bash from 'highlight.js/lib/languages/bash';
import javascript from 'highlight.js/lib/languages/javascript';
import json from 'highlight.js/lib/languages/json';
import MarkdownIt from 'markdown-it';

hljs.registerLanguage('bash', bash);
hljs.registerLanguage('javascript', javascript);
hljs.registerLanguage('json', json);

const MAX_COLORED = 60000;

// Safe HTML: highlight.js and markdown-it escape the text.
export const highlight = (code, language) =>
  hljs.getLanguage(language) && code.length < MAX_COLORED
    ? hljs.highlight(code, { language }).value
    : new MarkdownIt().utils.escapeHtml(code);

const markdown = new MarkdownIt({ html: false, highlight });

export const renderMarkdown = text => markdown.render(text || '');
