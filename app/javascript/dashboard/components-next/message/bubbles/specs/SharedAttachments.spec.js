import { nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactBubble from '../Contact.vue';
import LocationBubble from '../Location.vue';

const { attachment, permissions } = vi.hoisted(() => ({
  attachment: { value: {} },
  permissions: { value: true },
}));

vi.mock('../../provider.js', () => ({
  useMessageContext: () => ({
    attachments: ref([attachment.value]),
    sender: ref({ name: 'Bia' }),
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => permissions.value }),
}));

withFullI18n('pt_BR');

const show = (component, data) => {
  attachment.value = data;
  return mount(component, {
    global: { stubs: { BaseBubble: { template: '<div><slot /></div>' } } },
  });
};

describe('bubbles of a shared location or contact', () => {
  it('opens a contact of the account instead of saving it again', async () => {
    const data = {
      fallbackTitle: '+5511988887777',
      meta: { firstName: 'Maria', lastName: 'Souza', contactId: 7 },
    };
    const open = vi.spyOn(window, 'open').mockImplementation(() => {});
    permissions.value = true;
    const wrapper = show(ContactBubble, data);
    expect(wrapper.text()).toContain('Maria Souza');
    expect(wrapper.text()).toContain('+5511988887777');
    expect(wrapper.get('button').text()).toBe('Ver contato');
    await wrapper.get('button').trigger('click');
    expect(open.mock.calls[0][0]).toMatch(/\/contacts\/7$/);

    permissions.value = false;
    expect(show(ContactBubble, data).find('button').exists()).toBe(false);
  });

  it('still saves a contact that came from the customer', () => {
    const wrapper = show(ContactBubble, {
      fallbackTitle: '+5511988887777',
      meta: { firstName: 'Maria' },
    });
    expect(wrapper.get('button').text()).toBe('Salvar contato');
  });

  it('shows the coordinates of a location without a name', () => {
    const wrapper = show(LocationBubble, {
      coordinatesLat: -10.5,
      coordinatesLong: 20.25,
      fallbackTitle: null,
    });
    expect(wrapper.text()).toContain('-10.5, 20.25');
    expect(wrapper.get('a[target="_blank"]').attributes('href')).toBe(
      'https://maps.google.com/?q=-10.5,20.25'
    );
  });

  describe('map of a location', () => {
    let observed;
    beforeEach(() => {
      observed = [];
      window.IntersectionObserver = class {
        constructor(callback) {
          this.callback = callback;
        }

        observe(el) {
          observed.push({ el, callback: this.callback });
        }

        disconnect() {
          this.callback = null;
        }
      };
    });
    afterEach(() => {
      delete window.IntersectionObserver;
    });

    const place = {
      coordinatesLat: -23.005123456,
      coordinatesLong: -43.482876543,
      fallbackTitle: 'Padaria Central, Rua das Flores 10',
      meta: { name: 'Padaria Central', address: 'Rua das Flores 10' },
    };

    it('shows the name, the address and shorter coordinates', () => {
      const wrapper = show(LocationBubble, place);
      expect(wrapper.get('[data-test-id="location-heading"]').text()).toBe(
        'Padaria Central'
      );
      expect(wrapper.get('[data-test-id="location-address"]').text()).toBe(
        'Rua das Flores 10'
      );
      expect(wrapper.get('[data-test-id="location-coordinates"]').text()).toBe(
        '-23.00512, -43.48288'
      );
    });

    it('uses the title of a location that came from a channel', () => {
      const wrapper = show(LocationBubble, { ...place, meta: {} });
      expect(wrapper.get('[data-test-id="location-heading"]').text()).toBe(
        'Padaria Central, Rua das Flores 10'
      );
      expect(wrapper.find('[data-test-id="location-address"]').exists()).toBe(
        false
      );
    });

    it('loads the OpenStreetMap tiles only when the bubble is on the screen', async () => {
      const wrapper = show(LocationBubble, place);
      const map = wrapper.get('[data-test-id="location-map"]');
      expect(map.findAll('img')).toHaveLength(0);

      observed[0].callback([{ isIntersecting: true }]);
      await nextTick();

      const tiles = map.findAll('img').map(img => img.attributes('src'));
      expect(tiles.length).toBeGreaterThan(0);
      expect(tiles.length).toBeLessThanOrEqual(6);
      tiles.forEach(src =>
        expect(src).toMatch(
          /^https:\/\/tile\.openstreetmap\.org\/15\/\d+\/\d+\.png$/
        )
      );
      // The point (lat -23.00512, long -43.48288) is in tile 12426/18536.
      expect(tiles).toContain(
        'https://tile.openstreetmap.org/15/12426/18536.png'
      );
      expect(map.find('a[href$="/copyright"]').text()).toBe('© OpenStreetMap');
      expect(map.get('a').attributes('href')).toBe(
        'https://maps.google.com/?q=-23.005123456,-43.482876543'
      );
    });

    it('falls back to the icon when a tile does not load', async () => {
      const wrapper = show(LocationBubble, place);
      observed[0].callback([{ isIntersecting: true }]);
      await nextTick();
      await wrapper.get('[data-test-id="location-map"] img').trigger('error');

      expect(wrapper.find('[data-test-id="location-map"]').exists()).toBe(
        false
      );
      expect(wrapper.find('.i-ph-navigation-arrow-fill').exists()).toBe(true);
      expect(wrapper.text()).toContain('Padaria Central');
    });

    it('shows no map without coordinates', () => {
      const wrapper = show(LocationBubble, {
        coordinatesLat: 0,
        coordinatesLong: 0,
        fallbackTitle: 'Algum lugar',
      });
      expect(wrapper.find('[data-test-id="location-map"]').exists()).toBe(
        false
      );
      expect(wrapper.find('.i-ph-navigation-arrow-fill').exists()).toBe(true);
    });
  });
});
