import {
  CHOICE_TYPES,
  PAGE_LIMITS,
  hasHelper,
  isFieldBlock,
  maxLength,
} from './blocks';
import { UNIQUE_TARGETS } from './mapping';

// Checks the editor model before it is saved, with Meta's limits, so Meta has
// nothing left to refuse. Each problem points to the page (screenKey), the
// block (blockKey) and the input (target) so the editor can jump to it;
// `code` is a key of WHATSAPP_FLOWS.BUILDER.ERRORS.

const blank = value => !String(value ?? '').trim();
const length = value => String(value ?? '').length;

const blockIssues = block => {
  const issues = [];
  const add = (code, target, params = {}) =>
    issues.push({ code, blockKey: block.key, target, params });
  const checkLength = (value, target, limitTarget = target, params = {}) => {
    const max = maxLength(block, limitTarget);
    const count = length(value);
    if (max && count > max) add('TOO_LONG', target, { ...params, max, count });
  };

  if (block.type === 'heading' || block.type === 'text') {
    if (blank(block.text)) add('TEXT_EMPTY', 'text');
    else checkLength(block.text, 'text');
  }
  if (block.type === 'image' && blank(block.src)) add('IMAGE_EMPTY', 'src');
  if (isFieldBlock(block)) {
    if (blank(block.label)) add('LABEL_EMPTY', 'label');
    else checkLength(block.label, 'label');
  }
  if (hasHelper(block)) checkLength(block.helper, 'helper');
  if (CHOICE_TYPES.includes(block.type)) {
    const options = block.options || [];
    if (!options.length) add('OPTIONS_EMPTY', 'options');
    if (options.length > PAGE_LIMITS.options) {
      add('OPTIONS_TOO_MANY', 'options', {
        max: PAGE_LIMITS.options,
        count: options.length,
      });
    }
    options.forEach((option, index) => {
      const target = `option-${option.key}`;
      if (blank(option.title)) {
        add('OPTION_EMPTY', target, { number: index + 1 });
      } else {
        checkLength(option.title, target, 'option', { number: index + 1 });
      }
    });
  }
  return issues;
};

const countType = (blocks, type) =>
  blocks.filter(block => block.type === type).length;

const pageIssues = screen => {
  const issues = [];
  const blocks = screen.blocks || [];
  const add = (code, target, params = {}) =>
    issues.push({ code, screenKey: screen.key, target, params });

  if (blank(screen.title)) add('PAGE_TITLE_EMPTY', 'title');
  if (!blocks.length) add('PAGE_EMPTY', 'blocks');
  if (blocks.length > PAGE_LIMITS.blocks) {
    add('TOO_MANY_BLOCKS', 'blocks', {
      max: PAGE_LIMITS.blocks,
      count: blocks.length,
    });
  }
  const images = countType(blocks, 'image');
  if (images > PAGE_LIMITS.images) {
    add('TOO_MANY_IMAGES', 'blocks', {
      max: PAGE_LIMITS.images,
      count: images,
    });
  }
  const optIns = countType(blocks, 'optIn');
  if (optIns > PAGE_LIMITS.optIns) {
    add('TOO_MANY_OPTINS', 'blocks', {
      max: PAGE_LIMITS.optIns,
      count: optIns,
    });
  }
  if (blank(screen.footerLabel)) {
    add('FOOTER_EMPTY', 'footer');
  } else if (length(screen.footerLabel) > maxLength(null, 'footer')) {
    add('TOO_LONG', 'footer', {
      max: maxLength(null, 'footer'),
      count: length(screen.footerLabel),
    });
  }
  return issues;
};

export const validateFlowModel = model => {
  const issues = [];
  const screens = model?.screens || [];
  if (!screens.length) issues.push({ code: 'NO_PAGES', params: {} });

  // Name, e-mail and phone hold one answer each: a second field saved there
  // would overwrite the first.
  const savedTo = {};
  screens.forEach(screen => {
    issues.push(...pageIssues(screen));
    (screen.blocks || []).forEach(block => {
      blockIssues(block).forEach(issue =>
        issues.push({ ...issue, screenKey: screen.key })
      );
      if (!isFieldBlock(block) || !UNIQUE_TARGETS.includes(block.saveTo)) {
        return;
      }
      if (savedTo[block.saveTo]) {
        issues.push({
          code: 'SAVE_TO_TWICE',
          screenKey: screen.key,
          blockKey: block.key,
          target: 'saveTo',
          params: { field: savedTo[block.saveTo] },
        });
      } else {
        savedTo[block.saveTo] = block.label || '?';
      }
    });
  });
  return issues;
};
