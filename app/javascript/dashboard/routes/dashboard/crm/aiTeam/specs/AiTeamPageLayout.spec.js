import { mount } from '@vue/test-utils';
import { readFileSync } from 'fs';
import { resolve } from 'path';
import { withFullI18n } from 'test-i18n';
import AiTeamPageLayout from '../components/AiTeamPageLayout.vue';

withFullI18n('pt_BR');

// The real layout needs the store (help links): the stub keeps its slots in
// the same order, header first.
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: {
      title: String,
      description: String,
      stableScrollbar: Boolean,
    },
    template:
      '<div :data-stable="String(stableScrollbar)"><h1>{{ title }}</h1><p data-testid="header">{{ description }}</p><slot name="tabs" /><main><slot /></main></div>',
  },
}));
vi.mock('../components/AiTeamTabs.vue', () => ({
  default: { template: '<nav data-testid="tabs" />' },
}));

const mountLayout = intro =>
  mount(AiTeamPageLayout, {
    props: { intro },
    slots: { default: '<section data-testid="content" />' },
  });

describe('AiTeamPageLayout', () => {
  it('has the same header on every tab, with the tab text under the tabs', () => {
    const central = mountLayout('Texto da Central');
    const agents = mountLayout('Texto dos Agentes');
    const header = wrapper => [
      wrapper.get('h1').text(),
      wrapper.get('[data-testid="header"]').text(),
    ];
    expect(header(central)).toEqual([
      'Equipe de IA',
      'Converse com a IA, ligue os agentes e veja tudo o que eles fizeram.',
    ]);
    expect(header(agents)).toEqual(header(central));
    expect(central.attributes('data-stable')).toBe('true');

    const main = central.get('main');
    expect(main.get('[data-testid="ai-team-intro"]').text()).toBe(
      'Texto da Central'
    );
    // Header, tabs, then the text of the tab and its content.
    const order = central
      .findAll('[data-testid]')
      .map(item => item.attributes('data-testid'));
    expect(order).toEqual(['header', 'tabs', 'ai-team-intro', 'content']);
  });

  it('shows no empty text when a tab has none', () => {
    expect(mountLayout('').find('[data-testid="ai-team-intro"]').exists()).toBe(
      false
    );
  });

  it('is the frame of the three screens of the Equipe de IA', () => {
    ['AiTeamCentralPage', 'AiTeamSettingsPage', 'AiTeamActivityPage'].forEach(
      page => {
        const source = readFileSync(
          resolve(__dirname, `../pages/${page}.vue`),
          'utf8'
        );
        expect(source).toContain('<AiTeamPageLayout :intro=');
        expect(source).not.toContain('CrmPageLayout');
      }
    );
  });
});
