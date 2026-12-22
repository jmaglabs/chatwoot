import { mount } from '@vue/test-utils';
import ContactOtherNames from '../ContactOtherNames.vue';
import InternalNameLock from '../InternalNameLock.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountWith = (component, props) =>
  mount(component, { props, global: { directives: { tooltip: {} } } });

const shown = wrapper =>
  wrapper
    .findAll('[data-name-type]')
    .map(item => [item.attributes('data-name-type'), item.text()]);

describe('ContactOtherNames', () => {
  const contact = {
    name: 'Volney Fictício',
    internalName: '[TESTE] Cliente centro',
    whatsappName: '.volney',
  };

  it('lists the name and the WhatsApp name under the internal name', () => {
    const wrapper = mountWith(ContactOtherNames, { contact });

    expect(shown(wrapper)).toEqual([
      ['name', 'CONTACT_NAMES.HINTS.NAME:Volney Fictício'],
      ['whatsapp', 'CONTACT_NAMES.HINTS.WHATSAPP:~ .volney'],
    ]);
  });

  it('lists the internal name in places whose title is the name', () => {
    const wrapper = mountWith(ContactOtherNames, {
      contact,
      withInternal: true,
    });

    expect(shown(wrapper).map(([type]) => type)).toEqual([
      'internal',
      'whatsapp',
    ]);
  });

  it('renders nothing when the contact has a single name', () => {
    const wrapper = mountWith(ContactOtherNames, {
      contact: { name: 'Volney Fictício', whatsappName: 'volney fictício' },
    });

    expect(wrapper.find('[data-testid="contact-other-names"]').exists()).toBe(
      false
    );
  });
});

describe('InternalNameLock', () => {
  it('shows the lock only when the internal name is the one shown', () => {
    const withLock = mountWith(InternalNameLock, {
      contact: { name: 'Ana', internal_name: 'VIP' },
    });
    const withoutLock = mountWith(InternalNameLock, {
      contact: { name: 'Ana' },
    });

    expect(withLock.find('[data-testid="internal-name-lock"]').exists()).toBe(
      true
    );
    expect(
      withoutLock.find('[data-testid="internal-name-lock"]').exists()
    ).toBe(false);
  });
});
