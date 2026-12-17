import { CHOICE_TYPES, isFieldBlock } from './blocks';

// Checks the editor model before it is saved. Each problem points to the page
// (screenKey), the block (blockKey) and the input (target) so the editor can
// jump to it; `code` is a key of WHATSAPP_FLOWS.BUILDER.ERRORS.

const blank = value => !String(value ?? '').trim();

const blockIssues = block => {
  const issues = [];
  const add = (code, target, params = {}) =>
    issues.push({ code, blockKey: block.key, target, params });

  if (block.type === 'heading' || block.type === 'text') {
    if (blank(block.text)) add('TEXT_EMPTY', 'text');
  }
  if (block.type === 'image' && blank(block.src)) add('IMAGE_EMPTY', 'src');
  if (isFieldBlock(block) && blank(block.label)) add('LABEL_EMPTY', 'label');
  if (CHOICE_TYPES.includes(block.type)) {
    const options = block.options || [];
    if (!options.length) add('OPTIONS_EMPTY', 'options');
    options.forEach((option, index) => {
      if (blank(option.title)) {
        add('OPTION_EMPTY', `option-${option.key}`, { number: index + 1 });
      }
    });
  }
  return issues;
};

export const validateFlowModel = model => {
  const issues = [];
  const screens = model?.screens || [];
  if (!screens.length) issues.push({ code: 'NO_PAGES', params: {} });

  screens.forEach(screen => {
    const add = (code, target) =>
      issues.push({ code, screenKey: screen.key, target, params: {} });
    if (blank(screen.title)) add('PAGE_TITLE_EMPTY', 'title');
    if (!(screen.blocks || []).length) add('PAGE_EMPTY', 'blocks');
    if (blank(screen.footerLabel)) add('FOOTER_EMPTY', 'footer');
    (screen.blocks || []).forEach(block => {
      blockIssues(block).forEach(issue =>
        issues.push({ ...issue, screenKey: screen.key })
      );
    });
  });
  return issues;
};
