import { mount } from '@vue/test-utils';
import FileChip from '../File.vue';

// Fictional file name only.
const NAME = 'relatorio-trimestral-de-vendas-da-equipe-ficticia.pdf';
const mountChip = (props = {}) =>
  mount(FileChip, {
    props: {
      attachment: { dataUrl: `https://exemplo.test/arquivos/${NAME}` },
      ...props,
    },
    global: { stubs: { FileIcon: true, Icon: true } },
  });

describe('File chip', () => {
  it('shortens the name in chat bubbles', () => {
    const name = mountChip().get('span');

    expect(name.text()).not.toBe(NAME);
    expect(name.classes()).toContain('truncate');
  });

  it('shows the whole name, wrapped, when asked', () => {
    const name = mountChip({ fullName: true }).get('span');

    expect(name.text()).toBe(NAME);
    expect(name.classes()).not.toContain('truncate');
    expect(name.classes()).toContain('break-words');
  });
});
