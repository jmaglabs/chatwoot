import { mount } from '@vue/test-utils';
import SenderNameExamplePreview from '../SenderNameExamplePreview.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: name => name }),
}));

const RadioCard = {
  name: 'RadioCard',
  props: ['id', 'label', 'description', 'isActive'],
  template: '<div class="radio-card"><slot /></div>',
};

const mountPreview = props =>
  mount(SenderNameExamplePreview, {
    props,
    global: { stubs: { RadioCard, Avatar: true } },
  });

const cardTexts = wrapper =>
  wrapper.findAll('.radio-card').map(card => card.text().replace(/\s+/g, ' '));

describe('SenderNameExamplePreview', () => {
  it('shows the account name when the inbox has no business name', () => {
    const [friendly, professional] = cardTexts(
      mountPreview({ accountName: 'Acme Corp' })
    );

    expect(friendly).toContain('Smith');
    expect(friendly).toContain('Acme Corp');
    expect(professional).toContain('Acme Corp');
    expect(professional).not.toContain('Smith');
  });

  it('keeps the business name first when it is set', () => {
    const texts = cardTexts(
      mountPreview({ accountName: 'Acme Corp', businessName: 'Suporte Acme' })
    );

    texts.forEach(text => {
      expect(text).toContain('Suporte Acme');
      expect(text).not.toContain('Acme Corp');
    });
  });

  it('falls back to the installation name without account or business name', () => {
    const texts = cardTexts(mountPreview({}));

    texts.forEach(text => expect(text).toContain('Chatwoot'));
  });
});
