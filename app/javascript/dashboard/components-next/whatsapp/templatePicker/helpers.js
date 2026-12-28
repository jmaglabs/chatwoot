import {
  COMPONENT_TYPES,
  MEDIA_FORMATS,
  findComponentByType,
  processVariable,
} from 'dashboard/helper/templateHelper';
import { formattedParts } from 'dashboard/routes/dashboard/settings/templates/templateForm';
import { hasFlowButton } from 'dashboard/components/widgets/conversation/WhatsappFlows/helpers';

export const MOST_USED_LIMIT = 4;

const VARIABLE = /({{[^}]+}})/;

// "solicitacao_pagamento" => "Solicitacao pagamento"
export const readableName = name => {
  const words = String(name || '')
    .replace(/[_\s]+/g, ' ')
    .trim();
  return words.charAt(0).toUpperCase() + words.slice(1);
};

// The parts of the message the customer gets, whatever the template leaves out.
export const templateParts = template => {
  const find = type => findComponentByType(template, type);
  const header = find(COMPONENT_TYPES.HEADER);
  const format = header?.format?.toUpperCase();
  const callPermission = (template.components || []).some(
    ({ type }) => type?.toUpperCase() === 'CALL_PERMISSION_REQUEST'
  );

  return {
    header: format === 'TEXT' ? header.text || '' : '',
    media: [...MEDIA_FORMATS, 'LOCATION'].includes(format) ? format : '',
    body: find(COMPONENT_TYPES.BODY)?.text || '',
    footer: find(COMPONENT_TYPES.FOOTER)?.text || '',
    buttons: find(COMPONENT_TYPES.BUTTONS)?.buttons || [],
    callPermission,
  };
};

/**
 * Splits "Olá *{{1}}*" in pieces with their WhatsApp style. A variable is a
 * piece of its own, with the value typed for it, if any.
 */
export const textSegments = (text, values = {}) =>
  formattedParts(text).flatMap(({ text: part, style }) =>
    part
      .split(VARIABLE)
      .filter(Boolean)
      .map(piece => {
        if (!VARIABLE.test(piece)) return { text: piece, style };
        const variable = processVariable(piece);
        return { text: values?.[variable] || '', style, variable };
      })
  );

// "1" => "campo 1"; "nome_cliente" => "nome cliente"
export const variableLabel = (t, variable) =>
  /^\d+$/.test(variable)
    ? t('WHATSAPP_TEMPLATES.VARIABLE', { number: variable })
    : variable.replaceAll('_', ' ').trim();

// The sample Meta keeps for each variable of the header or of the body.
export const variableExamples = component => {
  const example = component?.example || {};
  const named =
    example.body_text_named_params || example.header_text_named_params;
  if (named) {
    return Object.fromEntries(
      named.map(item => [item.param_name, item.example])
    );
  }
  const list = [example.body_text?.[0] || example.header_text || []].flat();
  return Object.fromEntries(
    list.map((value, index) => [String(index + 1), value])
  );
};

export const isFlowTemplate = template =>
  hasFlowButton(findComponentByType(template, COMPONENT_TYPES.BUTTONS));

export const asksContactInfo = template =>
  templateParts(template).buttons.some(
    button => button.type?.toUpperCase() === 'REQUEST_CONTACT_INFO'
  );

const languageCode = template => template.language?.split(/[_-]/)[0];

const displayLanguage = (code, locale) => {
  try {
    const name = new Intl.DisplayNames([locale.replace('_', '-')], {
      type: 'language',
    }).of(code.replace('_', '-'));
    return name.charAt(0).toUpperCase() + name.slice(1);
  } catch {
    return code;
  }
};

// "Português", in the language of the screen. The country only shows when the
// same template exists for another one.
export const languageLabel = (template, locale, templates = []) => {
  if (!template.language) return '';
  const hasTwin = templates.some(
    other =>
      other.name === template.name &&
      other.language !== template.language &&
      languageCode(other) === languageCode(template)
  );
  return displayLanguage(
    hasTwin ? template.language : languageCode(template),
    locale
  );
};

// --- Search ------------------------------------------------------------------

const searchable = text =>
  String(text || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f*~]/g, '')
    .replace(/[_\s]+/g, ' ')
    .toLowerCase();

/** Name and text, without accents; every word must be there, in any order. */
export const searchTemplates = (templates, query) => {
  const words = searchable(query).split(' ').filter(Boolean);
  if (!words.length) return templates;

  return templates.filter(template => {
    const { header, body, footer, buttons } = templateParts(template);
    const text = searchable(
      [template.name, header, body, footer, ...buttons.map(b => b.text)].join(
        ' '
      )
    );
    return words.every(word => text.includes(word));
  });
};

// --- Usage -------------------------------------------------------------------

const usageKey = ({ name, language }) => `${name}:${language ?? ''}`;

/**
 * [{ template, recent, total }], the most sent in the last 90 days first, then
 * in the whole history, then by name.
 */
export const rankTemplates = (templates, usage = []) => {
  const counts = new Map(usage.map(item => [usageKey(item), item]));

  return templates
    .map(template => {
      const count = counts.get(usageKey(template));
      return {
        template,
        recent: count?.recent_count || 0,
        total: count?.total_count || 0,
      };
    })
    .sort(
      (a, b) =>
        b.recent - a.recent ||
        b.total - a.total ||
        a.template.name.localeCompare(b.template.name) ||
        usageKey(a.template).localeCompare(usageKey(b.template))
    );
};

/** The first ones that were really sent, and the rest, without repeating. */
export const splitMostUsed = ranked => {
  const mostUsed = ranked.slice(0, MOST_USED_LIMIT).filter(item => item.total);
  return { mostUsed, others: ranked.slice(mostUsed.length) };
};
