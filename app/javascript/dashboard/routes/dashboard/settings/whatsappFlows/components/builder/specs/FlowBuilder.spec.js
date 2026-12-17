import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { withFullI18n } from 'test-i18n';
import FlowBuilder from '../FlowBuilder.vue';
import { newBlock, newFlowModel } from '../blocks';
import { generateFlowJson } from '../generator';

withFullI18n();

const startModel = () =>
  newFlowModel({
    title: 'Dados',
    footerLabel: 'Submit',
    blocks: [{ ...newBlock('shortText'), label: 'Nome' }],
  });

const mountBuilder = (props = {}) =>
  mount(FlowBuilder, {
    props: { initialModel: startModel(), ...props },
    attachTo: document.body,
  });

const pages = wrapper =>
  wrapper
    .findAll('[data-test-id="flow-builder-page"]')
    .map(row => row.find('[data-test-id="flow-builder-page-select"]').text());
const lastModel = wrapper => wrapper.emitted('change').at(-1)[0];
const previewTitle = wrapper =>
  wrapper.find('[data-test-id="flow-phone-preview-title"]').text();

describe('FlowBuilder', () => {
  it('adds, renames, reorders and deletes pages', async () => {
    const wrapper = mountBuilder();
    expect(pages(wrapper)).toEqual(['1. Dados']);
    expect(
      wrapper.find('[data-test-id="flow-builder-page-remove"]').attributes()
    ).toHaveProperty('disabled');

    await wrapper
      .find('[data-test-id="flow-builder-add-page"]')
      .trigger('click');
    expect(pages(wrapper)).toEqual(['1. Dados', '2. Page 2']);
    // The old last page now goes on; the new one ends the flow.
    expect(lastModel(wrapper).screens.map(s => s.footerLabel)).toEqual([
      'Continue',
      'Submit',
    ]);
    expect(
      wrapper.find('[data-test-id="flow-builder-footer-hint"]').text()
    ).toBe('Last page: the button ends the flow and sends the answers.');

    await wrapper
      .find('[data-test-id="flow-builder-page-title"]')
      .setValue('Contato');
    expect(pages(wrapper)).toEqual(['1. Dados', '2. Contato']);
    expect(previewTitle(wrapper)).toBe('Contato');

    const secondRow = wrapper.findAll('[data-test-id="flow-builder-page"]')[1];
    await secondRow.find('[aria-label="Move up"]').trigger('click');
    expect(pages(wrapper)).toEqual(['1. Contato', '2. Dados']);
    expect(
      wrapper.find('[data-test-id="flow-builder-footer-hint"]').text()
    ).toBe('The button goes to the next page: Dados.');

    await wrapper
      .findAll('[data-test-id="flow-builder-page-remove"]')[0]
      .trigger('click');
    expect(pages(wrapper)).toEqual(['1. Dados']);
    wrapper.unmount();
  });

  it('adds every kind of block and shows it on the phone preview', async () => {
    const wrapper = mountBuilder();
    await wrapper
      .find('[data-test-id="flow-builder-add-singleChoice"]')
      .trigger('click');
    const blocks = wrapper.findAll('[data-test-id="flow-builder-block"]');
    const choice = blocks[1];
    expect(choice.find('[data-test-id="flow-builder-block-type"]').text()).toBe(
      'Option list (pick one)'
    );
    await choice.find('[data-test-id="flow-builder-label"]').setValue('Plano');
    const options = choice.findAll('[data-test-id="flow-builder-option"]');
    await options[0].setValue('Mensal');
    await options[1].setValue('Anual');
    await choice
      .find('[data-test-id="flow-builder-add-option"]')
      .trigger('click');
    expect(choice.findAll('[data-test-id="flow-builder-option"]')).toHaveLength(
      3
    );
    await choice.findAll('[aria-label="Remove option 3"]')[0].trigger('click');

    const preview = wrapper.find('[data-test-id="flow-phone-preview"]');
    expect(preview.text()).toContain('Plano');
    expect(preview.text()).toContain('Mensal');
    expect(preview.text()).toContain('Anual');

    // Optional answers are marked on the phone, like WhatsApp does.
    await choice
      .find('[data-test-id="flow-builder-required"]')
      .trigger('click');
    expect(preview.text()).toContain('Plano (optional)');

    const json = generateFlowJson(lastModel(wrapper));
    expect(json.screens[0].layout.children[1]).toEqual({
      type: 'RadioButtonsGroup',
      name: 'plano',
      label: 'Plano',
      'data-source': [
        { id: 'mensal', title: 'Mensal' },
        { id: 'anual', title: 'Anual' },
      ],
    });

    await blocks[0]
      .find('[data-test-id="flow-builder-block-remove"]')
      .trigger('click');
    expect(wrapper.findAll('[data-test-id="flow-builder-block"]')).toHaveLength(
      1
    );
    wrapper.unmount();
  });

  it('walks through the pages on the preview with the footer button', async () => {
    const wrapper = mountBuilder();
    await wrapper
      .find('[data-test-id="flow-builder-add-page"]')
      .trigger('click');
    await wrapper
      .findAll('[data-test-id="flow-builder-page-select"]')[0]
      .trigger('click');
    expect(previewTitle(wrapper)).toBe('Dados');

    const footer = () =>
      wrapper.find('[data-test-id="flow-phone-preview-footer"]');
    expect(footer().text()).toBe('Continue');
    await footer().trigger('click');
    expect(previewTitle(wrapper)).toBe('Page 2');
    // The editor follows the page shown on the phone.
    expect(
      wrapper.find('[data-test-id="flow-builder-page-title"]').element.value
    ).toBe('Page 2');
    await footer().trigger('click');
    expect(
      wrapper.find('[data-test-id="flow-phone-preview"]').text()
    ).toContain('End of the flow');
    wrapper.unmount();
  });

  it('lists the problems only after a save attempt and jumps to the field', async () => {
    const wrapper = mountBuilder();
    await wrapper.find('[data-test-id="flow-builder-label"]').setValue('');
    expect(wrapper.find('[data-test-id="flow-builder-issues"]').exists()).toBe(
      false
    );
    expect(wrapper.vm.issues).toHaveLength(1);

    await wrapper.setProps({ showErrors: true });
    const issue = wrapper.find('[data-test-id="flow-builder-issue"]');
    expect(issue.text()).toBe('Dados · Short text: Write the question.');
    await issue.trigger('click');
    await nextTick();
    expect(document.activeElement).toBe(
      wrapper.find('[data-test-id="flow-builder-label"]').element
    );
    wrapper.unmount();
  });

  it('turns the preview into a tab on small screens', async () => {
    const wrapper = mountBuilder();
    const previewColumn = () =>
      wrapper.find('[data-test-id="flow-phone-preview"]').element.parentElement
        .parentElement;
    expect(previewColumn().className).toContain('hidden lg:block');

    await wrapper
      .find('[data-test-id="flow-builder-tab-preview"]')
      .trigger('click');
    expect(previewColumn().className).not.toContain('hidden');
    expect(
      wrapper.find('[data-test-id="flow-builder-page-editor"]').element
        .parentElement.className
    ).toContain('hidden lg:flex');
    wrapper.unmount();
  });

  it('refuses images that are not JPG or PNG or are over 300 KB', async () => {
    const wrapper = mountBuilder();
    await wrapper
      .find('[data-test-id="flow-builder-add-image"]')
      .trigger('click');
    const input = wrapper.find('[data-test-id="flow-builder-image-file"]');
    const choose = async file => {
      Object.defineProperty(input.element, 'files', {
        value: [file],
        configurable: true,
      });
      await input.trigger('change');
    };

    await choose(new File(['x'], 'a.gif', { type: 'image/gif' }));
    expect(
      wrapper.find('[data-test-id="flow-builder-image-error"]').text()
    ).toBe('Use a JPG or PNG image.');

    await choose(
      new File([new Uint8Array(301 * 1024)], 'b.png', { type: 'image/png' })
    );
    expect(
      wrapper.find('[data-test-id="flow-builder-image-error"]').text()
    ).toBe('The image is over 300 KB. Choose a smaller one.');

    // Three images per page at most (Meta's limit).
    await wrapper
      .find('[data-test-id="flow-builder-add-image"]')
      .trigger('click');
    await wrapper
      .find('[data-test-id="flow-builder-add-image"]')
      .trigger('click');
    expect(
      wrapper.find('[data-test-id="flow-builder-add-image"]').attributes()
    ).toHaveProperty('disabled');
    wrapper.unmount();
  });

  it('counts characters against Meta limits and warns while typing', async () => {
    const wrapper = mountBuilder();
    const block = wrapper.find('[data-test-id="flow-builder-block"]');
    const counts = () =>
      wrapper
        .findAll('[data-test-id="flow-builder-char-count"]')
        .map(node => node.text());
    // Label 4/20 and the footer button 6/35; help only once typed.
    expect(counts()).toEqual(['4/20', '6/35']);

    await block
      .find('[data-test-id="flow-builder-label"]')
      .setValue('What is your full name?');
    const label = block.find('[data-test-id="flow-builder-label"]');
    expect(label.classes()).toContain('!outline-n-ruby-9');
    expect(block.text()).toContain('At most 20 characters.');
    expect(block.text()).toContain(
      'Keep the question short and explain the rest in the help text.'
    );

    await wrapper
      .find('[data-test-id="flow-builder-footer"]')
      .setValue('a'.repeat(36));
    expect(counts()).toEqual(['23/20', '36/35']);
    expect(wrapper.text()).toContain('At most 35 characters.');
    // Still saved in the model, so nothing typed is lost.
    expect(lastModel(wrapper).screens[0].footerLabel).toHaveLength(36);
    wrapper.unmount();
  });

  it('stops adding options at 20 and blocks at the page limit', async () => {
    const options = Array.from({ length: 20 }, (_, i) => ({
      key: `o${i}`,
      title: `Option ${i}`,
    }));
    const model = startModel();
    model.screens[0].blocks = [
      { ...newBlock('singleChoice'), label: 'Pick', options },
      ...Array.from({ length: 48 }, () => ({
        ...newBlock('text'),
        text: 'Hi',
      })),
    ];
    const wrapper = mountBuilder({ initialModel: model });
    expect(
      wrapper.find('[data-test-id="flow-builder-add-option"]').exists()
    ).toBe(false);
    ['text', 'shortText', 'image', 'optIn'].forEach(type =>
      expect(
        wrapper.find(`[data-test-id="flow-builder-add-${type}"]`).attributes()
      ).toHaveProperty('disabled')
    );
    expect(wrapper.text()).toContain(
      'This page reached the limit of 49 blocks. Create another page.'
    );
    wrapper.unmount();
  });

  it('starts over when a template replaces the model', async () => {
    const wrapper = mountBuilder();
    const template = newFlowModel({
      title: 'Agenda',
      footerLabel: 'Book',
      blocks: [{ ...newBlock('date'), label: 'Day' }],
    });
    await wrapper.setProps({ initialModel: template });
    expect(pages(wrapper)).toEqual(['1. Agenda']);
    expect(previewTitle(wrapper)).toBe('Agenda');
    expect(
      wrapper.find('[data-test-id="flow-builder-label"]').element.value
    ).toBe('Day');
    wrapper.unmount();
  });
  it('saves an answer on the contact and points out a repeated destination', async () => {
    const wrapper = mountBuilder({
      showErrors: true,
      contactAttributes: [
        { attribute_key: 'cidade', attribute_display_name: 'Cidade' },
      ],
    });
    const selects = () =>
      wrapper.findAll('[data-test-id="flow-builder-save-to"]');
    expect(
      selects()[0]
        .findAll('option')
        .map(option => option.text())
    ).toEqual(['Do not save', 'Name', 'Email', 'Phone', 'Cidade']);
    await selects()[0].setValue('name');
    expect(lastModel(wrapper).screens[0].blocks[0].saveTo).toBe('name');

    await wrapper
      .find('[data-test-id="flow-builder-add-shortText"]')
      .trigger('click');
    await wrapper
      .findAll('[data-test-id="flow-builder-label"]')[1]
      .setValue('Apelido');
    await selects()[1].setValue('name');
    expect(
      wrapper.find('[data-test-id="flow-builder-save-to-error"]').text()
    ).toBe(
      'The field "Nome" already saves here. Pick another one or "Do not save".'
    );

    await selects()[1].setValue('phone');
    expect(
      wrapper.find('[data-test-id="flow-builder-save-to-error"]').exists()
    ).toBe(false);
    expect(wrapper.text()).toContain(
      'Only saved when the contact has no phone yet.'
    );
    wrapper.unmount();
  });
});
