import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/crmChatbots.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/crmChatbots.json';
import { BLOCK_TYPES, LIMITS, TRIGGER_TYPES } from './constants';
import { blockExits, cleanFlow } from './flow';
import {
  TEMPLATE_IDS,
  templateDescription,
  templateFlow,
  templateName,
} from './templates';

const translator = (locale, messages) => {
  const missing = [];
  const i18n = createI18n({
    legacy: false,
    locale,
    messages: { [locale]: messages },
    missing: (_, key) => missing.push(key),
  });
  return { t: i18n.global.t, missing };
};

const texts = flow =>
  flow.blocks.flatMap(block => [
    ...(block.type === 'condition' ? [] : [block.text]),
    ...(block.options || []).map(option => option.title),
  ]);

describe.each([
  ['pt_BR', ptBR],
  ['en', en],
])('ready-made flows in %s', (locale, messages) => {
  it.each(TEMPLATE_IDS)('%s is a whole flow', id => {
    const { t, missing } = translator(locale, messages);
    const flow = templateFlow(id, t);
    const ids = flow.blocks.map(block => block.id);

    expect(templateName(id, t)).not.toBe('');
    expect(templateDescription(id, t)).not.toBe('');
    expect(flow.triggers.length).toBeGreaterThan(0);
    flow.triggers.forEach(trigger =>
      expect(TRIGGER_TYPES).toContain(trigger.type)
    );
    expect(ids).toContain(flow.start);
    expect(new Set(ids).size).toBe(ids.length);
    flow.blocks.forEach(block => {
      expect(block.id).toMatch(/^[A-Za-z0-9_-]{1,40}$/);
      expect(BLOCK_TYPES).toContain(block.type);
      blockExits(block)
        .filter(exit => exit.target)
        .forEach(exit => expect(ids).toContain(exit.target));
      (block.options || []).forEach(option =>
        expect(option.title.length).toBeLessThanOrEqual(LIMITS.OPTION_MAX)
      );
    });
    texts(flow).forEach(text => {
      expect(text).toBeTruthy();
      expect(text).not.toMatch(/CRM_CHATBOTS/);
    });
    expect(missing).toEqual([]);
    expect(cleanFlow(flow)).toEqual(flow);
  });

  it('greets by the first name of the customer', () => {
    const { t } = translator(locale, messages);
    expect(templateFlow('welcome', t).blocks[0].text).toContain(
      '{{contact.first_name}}'
    );
  });
});

it('has no flow for an unknown template', () => {
  expect(templateFlow('nope', key => key)).toBeNull();
});
