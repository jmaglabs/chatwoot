import languagesConfig from '../../../../../config/initializers/languages.rb?raw';
import { createI18n } from 'vue-i18n';
import messages from '../index';

const localeFiles = import.meta.glob('../locale/*/*.json', {
  eager: true,
  import: 'default',
});

const leaves = (node, prefix = '') =>
  Object.entries(node).flatMap(([key, value]) => {
    const path = prefix ? `${prefix}.${key}` : key;
    if (value && typeof value === 'object') return leaves(value, path);
    return typeof value === 'string' ? [path] : [];
  });

// Captain was removed from this fork, so the keys that upstream still adds for
// its screens are never shown.
const UNTRANSLATED_PREFIXES = ['CAPTAIN.'];

describe('dashboard i18n', () => {
  it('bundles exactly the locales enabled in the backend', () => {
    const enabledLocales = Array.from(
      languagesConfig.matchAll(/iso_639_1_code: '([^']+)', enabled: true/g),
      match => match[1]
    );

    expect(Object.keys(messages).sort()).toEqual(enabledLocales.sort());
  });

  it('merges every file of a bundled locale without overwriting a key', () => {
    Object.entries(localeFiles).forEach(([path, translations]) => {
      const locale = path.split('/')[2];
      if (!messages[locale]) return;

      Object.entries(translations).forEach(([key, value]) => {
        expect(messages[locale][key], `${path} ${key}`).toEqual(value);
      });
    });
  });

  it('translates every English message to pt_BR', () => {
    const translated = new Set(leaves(messages.pt_BR));
    const missing = leaves(messages.en).filter(
      key =>
        !translated.has(key) &&
        !UNTRANSLATED_PREFIXES.some(prefix => key.startsWith(prefix))
    );

    expect(missing).toEqual([]);
  });

  it('compiles every message of the bundled locales without syntax errors', () => {
    const errors = [];
    const errorSpy = vi
      .spyOn(console, 'error')
      .mockImplementation(error => errors.push(String(error)));
    const warnSpy = vi.spyOn(console, 'warn').mockImplementation(() => {});

    ['en', 'pt_BR'].forEach(locale => {
      const i18n = createI18n({
        legacy: false,
        locale,
        messages: { [locale]: messages[locale] },
        missingWarn: false,
        fallbackWarn: false,
      });
      leaves(messages[locale]).forEach(key => {
        const before = errors.length;
        try {
          // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
          i18n.global.t(key);
        } catch (error) {
          errors.push(String(error));
        }
        if (errors.length > before) errors.push(`  in ${locale}: ${key}`);
      });
    });

    errorSpy.mockRestore();
    warnSpy.mockRestore();
    expect(errors).toEqual([]);
  });
});
