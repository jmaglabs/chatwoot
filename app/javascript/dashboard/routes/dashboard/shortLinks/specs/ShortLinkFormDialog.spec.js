import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import ShortLinkFormDialog from '../components/ShortLinkFormDialog.vue';
import {
  DialogStub,
  LINKS_BASE,
  aLink,
  box,
  byId,
  field,
  pending,
  refusal,
  speak,
} from './helpers';

vi.mock('dashboard/api/shortLinks', () => ({
  default: { create: vi.fn(), update: vi.fn(), campaigns: vi.fn() },
}));

enableAutoUnmount(afterEach);

const DESTINATION = 'https://www.exemplo.com/pagina';
// Dates in the time of the device, as the field shows them.
const AHEAD = '2099-01-01T10:00';
const BEHIND = '2020-01-01T10:00';
const seconds = local => new Date(local).getTime() / 1000;

const TAGS = [
  'utm_campaign',
  'utm_source',
  'utm_medium',
  'utm_term',
  'utm_content',
];
const TEXTS = {
  destinationHint: 'A página que o link curto abre.',
  destinationRequired: 'Informe o endereço que o link deve abrir.',
  endingInvalid:
    'Use de 3 a 50 caracteres: letras sem acento, números, hífen ou sublinhado, começando e terminando com letra ou número.',
  endingFixed:
    'O final de um link não pode ser alterado. Para outro final, crie outro link.',
  expiresHint:
    'Depois dessa data e hora o link para de abrir. Em branco, ele não expira.',
  expiresPast: 'A validade precisa ser uma data e hora futuras.',
  limitHint:
    'O link para de abrir quando chegar a esse total de cliques. Prévias e robôs não contam. Em branco, não há limite.',
  limitInvalid: 'O limite precisa ser um número de 1 a 1.000.000.000.',
  limitReached: 'O limite precisa ser maior que os cliques que o link já tem.',
  error: 'Não foi possível salvar o link. Tente de novo.',
};
const LIMIT = 'short-link-max-clicks';

const saved = (changes = {}) => ({ data: { payload: aLink(changes) } });
const alreadyTyped = {
  data: {
    payload: [
      { name: 'inverno', links_count: 2, clicks_count: 10 },
      { name: 'verao', links_count: 1, clicks_count: 0 },
    ],
    meta: { sources: ['instagram'], mediums: ['social', 'impresso'] },
  },
};

const show = async (link = null, locale = 'pt_BR') => {
  speak(locale);
  const wrapper = mount(ShortLinkFormDialog, {
    props: { baseUrl: LINKS_BASE },
    global: { stubs: { Dialog: DialogStub } },
  });
  wrapper.vm.open(link);
  await flushPromises();
  return wrapper;
};

const submit = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};
const type = (wrapper, id, value) => field(wrapper, id).setValue(value);
const leave = (wrapper, id) => field(wrapper, id).trigger('blur');
const valueOf = (wrapper, id) => field(wrapper, id).element.value;
// What is written under a field: its tip or its error.
const under = (wrapper, id) => box(wrapper, id).find('p');
const isRefused = (wrapper, id) =>
  box(wrapper, id).attributes('data-refused') === '';
const openCampaign = wrapper =>
  byId(wrapper, 'short-link-campaign-open').trigger('click');

describe('ShortLinkFormDialog', () => {
  beforeEach(() => {
    ShortLinksAPI.create.mockResolvedValue(saved());
    ShortLinksAPI.update.mockResolvedValue(saved());
    ShortLinksAPI.campaigns.mockResolvedValue(alreadyTyped);
  });

  describe('for a new link', () => {
    it('asks for the destination and leaves the rest as an option', async () => {
      const wrapper = await show();

      expect(byId(wrapper, 'dialog-title').text()).toBe('Novo link curto');
      expect(byId(wrapper, 'dialog-confirm').text()).toBe('Criar link');
      expect(byId(wrapper, 'dialog-cancel').text()).toBe('Cancelar');

      const labels = [
        'destination',
        'name',
        'ending',
        'expires',
        'max-clicks',
      ].map(name => box(wrapper, `short-link-${name}`).get('label').text());
      expect(labels).toEqual([
        'Endereço de destino',
        'Nome (opcional)',
        'Final do link (opcional)',
        'Validade (opcional)',
        'Limite de cliques (opcional)',
      ]);
      expect(under(wrapper, 'short-link-destination').text()).toBe(
        TEXTS.destinationHint
      );
      expect(under(wrapper, 'short-link-expires').text()).toBe(
        TEXTS.expiresHint
      );
      expect(field(wrapper, 'short-link-expires').attributes('type')).toBe(
        'datetime-local'
      );
      expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitHint);
      expect(field(wrapper, LIMIT).attributes()).toMatchObject({
        type: 'text',
        inputmode: 'numeric',
        placeholder: 'Ex.: 100',
      });
      expect(
        ['destination', 'name', 'ending'].map(name =>
          field(wrapper, `short-link-${name}`).attributes('maxlength')
        )
      ).toEqual(['2048', '120', '50']);

      expect(byId(wrapper, 'short-link-address').exists()).toBe(false);
      expect(byId(wrapper, 'short-link-expires-clear').exists()).toBe(false);
      expect(byId(wrapper, 'short-link-campaign').exists()).toBe(false);
      expect(byId(wrapper, 'short-link-campaign-open').text()).toBe(
        'Informar campanha'
      );
      expect(byId(wrapper, 'short-link-error').exists()).toBe(false);
      expect(wrapper.find('[data-refused]').exists()).toBe(false);
      expect(wrapper.text()).not.toContain(TEXTS.endingFixed);
    });

    it('asks for the destination when the person leaves it empty', async () => {
      const wrapper = await show();

      await leave(wrapper, 'short-link-destination');

      expect(under(wrapper, 'short-link-destination').text()).toBe(
        TEXTS.destinationRequired
      );
      expect(isRefused(wrapper, 'short-link-destination')).toBe(true);
      expect(isRefused(wrapper, 'short-link-ending')).toBe(false);
    });

    it('does not save without the destination', async () => {
      const wrapper = await show();

      await type(wrapper, 'short-link-destination', '   ');
      expect(isRefused(wrapper, 'short-link-destination')).toBe(false);
      await submit(wrapper);

      expect(under(wrapper, 'short-link-destination').text()).toBe(
        TEXTS.destinationRequired
      );
      expect(ShortLinksAPI.create).not.toHaveBeenCalled();
      expect(wrapper.emitted('saved')).toBeUndefined();
      expect(byId(wrapper, 'dialog').exists()).toBe(true);

      await type(wrapper, 'short-link-destination', DESTINATION);

      expect(under(wrapper, 'short-link-destination').text()).toBe(
        TEXTS.destinationHint
      );
      expect(isRefused(wrapper, 'short-link-destination')).toBe(false);
    });

    it('shows the address the link will have while the ending is typed', async () => {
      const wrapper = await show();

      await type(wrapper, 'short-link-ending', ' Promo-Inverno ');
      expect(byId(wrapper, 'short-link-address').text()).toBe(
        'Endereço do link: links.exemplo.com/promo-inverno'
      );

      await type(wrapper, 'short-link-ending', 'ab');
      expect(byId(wrapper, 'short-link-address').exists()).toBe(false);
      // No complaint while the person is still typing.
      expect(isRefused(wrapper, 'short-link-ending')).toBe(false);

      await leave(wrapper, 'short-link-ending');
      expect(under(wrapper, 'short-link-ending').text()).toBe(
        TEXTS.endingInvalid
      );
      expect(isRefused(wrapper, 'short-link-ending')).toBe(true);
    });

    it.each(['ab', 'promoção', '-promo', 'promo-', 'a b c', 'promo/2'])(
      'does not save with the ending "%s"',
      async ending => {
        const wrapper = await show();

        await type(wrapper, 'short-link-destination', DESTINATION);
        await type(wrapper, 'short-link-ending', ending);
        await submit(wrapper);

        expect(ShortLinksAPI.create).not.toHaveBeenCalled();
        expect(under(wrapper, 'short-link-ending').text()).toBe(
          TEXTS.endingInvalid
        );
        expect(byId(wrapper, 'short-link-address').exists()).toBe(false);
      }
    );

    it('sends everything that was filled in', async () => {
      const link = aLink({
        slug: 'promo-inverno',
        short_url: `${LINKS_BASE}/promo-inverno`,
      });
      ShortLinksAPI.create.mockResolvedValue({ data: { payload: link } });
      const wrapper = await show();

      await type(wrapper, 'short-link-destination', ` ${DESTINATION}  `);
      await type(wrapper, 'short-link-name', ' Promoção de inverno ');
      await type(wrapper, 'short-link-ending', 'Promo-Inverno');
      await type(wrapper, 'short-link-expires', AHEAD);
      await type(wrapper, LIMIT, '250');
      await openCampaign(wrapper);
      await type(wrapper, 'short-link-utm_campaign', 'Promoção de Inverno');
      await type(wrapper, 'short-link-utm_source', 'Instagram');
      await type(wrapper, 'short-link-utm_medium', 'social');
      await submit(wrapper);

      expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.create.mock.calls[0]).toEqual([
        {
          destination_url: DESTINATION,
          title: 'Promoção de inverno',
          slug: 'promo-inverno',
          expires_at: new Date(AHEAD).toISOString(),
          max_clicks: 250,
          utm_campaign: 'promocao-de-inverno',
          utm_source: 'instagram',
          utm_medium: 'social',
          utm_term: '',
          utm_content: '',
        },
      ]);
      expect(ShortLinksAPI.update).not.toHaveBeenCalled();
      expect(wrapper.emitted('saved')).toEqual([[{ link, isNew: true }]]);
      expect(byId(wrapper, 'dialog').exists()).toBe(false);
    });

    it('leaves the ending to the server and sends no validity when none was chosen', async () => {
      const wrapper = await show();

      await type(wrapper, 'short-link-destination', DESTINATION);
      await submit(wrapper);

      const [data] = ShortLinksAPI.create.mock.calls[0];
      expect(Object.keys(data).sort()).toEqual(
        ['destination_url', 'slug', 'title', ...TAGS].sort()
      );
      expect(data.slug).toBe('');
      expect(data.title).toBe('');
      expect(TAGS.map(tag => data[tag])).toEqual(['', '', '', '', '']);
    });

    it('refuses a validity that has passed and lets the person take it off', async () => {
      const wrapper = await show();

      await type(wrapper, 'short-link-destination', DESTINATION);
      await type(wrapper, 'short-link-expires', BEHIND);
      expect(isRefused(wrapper, 'short-link-expires')).toBe(false);
      await submit(wrapper);

      expect(under(wrapper, 'short-link-expires').text()).toBe(
        TEXTS.expiresPast
      );
      expect(isRefused(wrapper, 'short-link-expires')).toBe(true);
      expect(ShortLinksAPI.create).not.toHaveBeenCalled();

      const clear = byId(wrapper, 'short-link-expires-clear');
      expect(clear.text()).toBe('Tirar a validade');
      expect(clear.attributes('type')).toBe('button');
      await clear.trigger('click');

      expect(valueOf(wrapper, 'short-link-expires')).toBe('');
      expect(byId(wrapper, 'short-link-expires-clear').exists()).toBe(false);
      expect(under(wrapper, 'short-link-expires').text()).toBe(
        TEXTS.expiresHint
      );

      await submit(wrapper);

      expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
      expect('expires_at' in ShortLinksAPI.create.mock.calls[0][0]).toBe(false);
    });

    it('keeps only the digits of the limit of clicks, in sight of the person', async () => {
      const wrapper = await show();

      await type(wrapper, 'short-link-destination', DESTINATION);
      await type(wrapper, LIMIT, '12');
      // The same digits with something else: the field goes back to them.
      await type(wrapper, LIMIT, '12a');
      expect(valueOf(wrapper, LIMIT)).toBe('12');

      await type(wrapper, LIMIT, ' 1.000 ');
      expect(valueOf(wrapper, LIMIT)).toBe('1000');
      expect(isRefused(wrapper, LIMIT)).toBe(false);

      await submit(wrapper);

      expect(ShortLinksAPI.create.mock.calls[0][0].max_clicks).toBe(1000);

      wrapper.vm.open();
      await flushPromises();
      await type(wrapper, 'short-link-destination', DESTINATION);
      await type(wrapper, LIMIT, 'cem');
      expect(valueOf(wrapper, LIMIT)).toBe('');
      await submit(wrapper);

      expect(ShortLinksAPI.create).toHaveBeenCalledTimes(2);
      expect('max_clicks' in ShortLinksAPI.create.mock.calls[1][0]).toBe(false);
    });

    it.each(['0', '000', '1000000001', '99999999999'])(
      'does not take %s as the limit of clicks',
      async typed => {
        const wrapper = await show();

        await type(wrapper, 'short-link-destination', DESTINATION);
        await type(wrapper, LIMIT, typed);
        expect(isRefused(wrapper, LIMIT)).toBe(false);
        await submit(wrapper);

        expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitInvalid);
        expect(isRefused(wrapper, LIMIT)).toBe(true);
        expect(ShortLinksAPI.create).not.toHaveBeenCalled();

        await type(wrapper, LIMIT, '1000000000');
        expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitHint);
        await submit(wrapper);

        expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
        expect(ShortLinksAPI.create.mock.calls[0][0].max_clicks).toBe(
          1000000000
        );
      }
    );

    it('complains of the limit of clicks when the person leaves the field', async () => {
      const wrapper = await show();

      await type(wrapper, LIMIT, '0');
      expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitHint);
      await leave(wrapper, LIMIT);

      expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitInvalid);

      await type(wrapper, LIMIT, '');

      expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitHint);
      expect(isRefused(wrapper, LIMIT)).toBe(false);
    });

    it('complains of a validity that has passed when the person leaves the field', async () => {
      const wrapper = await show();

      await type(wrapper, 'short-link-expires', BEHIND);
      await leave(wrapper, 'short-link-expires');

      expect(under(wrapper, 'short-link-expires').text()).toBe(
        TEXTS.expiresPast
      );

      await type(wrapper, 'short-link-expires', AHEAD);

      expect(under(wrapper, 'short-link-expires').text()).toBe(
        TEXTS.expiresHint
      );
    });

    it('opens the campaign fields and suggests what other links have', async () => {
      const wrapper = await show();
      expect(ShortLinksAPI.campaigns).toHaveBeenCalledTimes(1);

      await openCampaign(wrapper);

      expect(byId(wrapper, 'short-link-campaign-open').exists()).toBe(false);
      expect(byId(wrapper, 'short-link-campaign').get('legend').text()).toBe(
        'Campanha (opcional)'
      );
      expect(
        TAGS.map(tag => box(wrapper, `short-link-${tag}`).get('label').text())
      ).toEqual(['Campanha', 'Origem', 'Meio', 'Termo', 'Conteúdo']);
      expect(
        TAGS.map(tag => under(wrapper, `short-link-${tag}`).text())
      ).toEqual(TAGS.map(tag => `No endereço: ${tag}`));
      expect(
        TAGS.map(tag =>
          field(wrapper, `short-link-${tag}`).attributes('maxlength')
        )
      ).toEqual(['100', '100', '100', '100', '100']);

      const suggested = list =>
        wrapper
          .findAll(`datalist#short-link-${list} option`)
          .map(option => option.element.value);
      expect(suggested('campaigns')).toEqual(['inverno', 'verao']);
      expect(suggested('sources')).toEqual(['instagram']);
      expect(suggested('mediums')).toEqual(['social', 'impresso']);
      expect(
        TAGS.map(tag => field(wrapper, `short-link-${tag}`).attributes('list'))
      ).toEqual([
        'short-link-campaigns',
        'short-link-sources',
        'short-link-mediums',
        undefined,
        undefined,
      ]);
    });

    it('works without the suggestions', async () => {
      ShortLinksAPI.campaigns.mockRejectedValue(new Error('network'));
      const wrapper = await show();

      await openCampaign(wrapper);
      expect(wrapper.findAll('datalist option')).toHaveLength(0);

      await type(wrapper, 'short-link-destination', DESTINATION);
      await type(wrapper, 'short-link-utm_campaign', 'inverno');
      await submit(wrapper);

      expect(ShortLinksAPI.create.mock.calls[0][0].utm_campaign).toBe(
        'inverno'
      );
      expect(wrapper.emitted('saved')).toHaveLength(1);
    });

    it('shows a campaign tag as it is kept when the person leaves the field', async () => {
      const wrapper = await show();

      await openCampaign(wrapper);
      await type(wrapper, 'short-link-utm_campaign', '  Promoção de Inverno ');
      await leave(wrapper, 'short-link-utm_campaign');

      expect(valueOf(wrapper, 'short-link-utm_campaign')).toBe(
        'promocao-de-inverno'
      );
    });
  });

  describe('for a link already made', () => {
    const link = aLink({
      expires_at: seconds(AHEAD),
      max_clicks: 500,
      utm_campaign: 'inverno',
      utm_source: 'instagram',
    });

    it('shows what the link has and keeps its ending', async () => {
      const wrapper = await show(link);

      expect(byId(wrapper, 'dialog-title').text()).toBe('Editar link');
      expect(byId(wrapper, 'dialog-confirm').text()).toBe('Salvar');
      expect(valueOf(wrapper, 'short-link-destination')).toBe(DESTINATION);
      expect(valueOf(wrapper, 'short-link-name')).toBe('Promoção de inverno');
      expect(byId(wrapper, 'short-link-ending').exists()).toBe(false);
      expect(byId(wrapper, 'short-link-address').text()).toBe(
        'Endereço do link: links.exemplo.com/promo'
      );
      expect(byId(wrapper, 'short-link-form').text()).toContain(
        TEXTS.endingFixed
      );
      expect(valueOf(wrapper, 'short-link-expires')).toBe(AHEAD);
      expect(byId(wrapper, 'short-link-expires-clear').exists()).toBe(true);
      expect(valueOf(wrapper, LIMIT)).toBe('500');
      // Without clicks, there is nothing to tell about them.
      expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitHint);
      expect(byId(wrapper, 'short-link-campaign').exists()).toBe(true);
      expect(byId(wrapper, 'short-link-campaign-open').exists()).toBe(false);
      expect(TAGS.map(tag => valueOf(wrapper, `short-link-${tag}`))).toEqual([
        'inverno',
        'instagram',
        '',
        '',
        '',
      ]);
      expect(wrapper.find('[data-refused]').exists()).toBe(false);
    });

    it('keeps the campaign closed when the link has none', async () => {
      const wrapper = await show(aLink({ title: null }));

      expect(valueOf(wrapper, 'short-link-name')).toBe('');
      expect(valueOf(wrapper, 'short-link-expires')).toBe('');
      expect(valueOf(wrapper, LIMIT)).toBe('');
      expect(byId(wrapper, 'short-link-campaign').exists()).toBe(false);
      expect(byId(wrapper, 'short-link-campaign-open').exists()).toBe(true);
    });

    it('saves the changes without sending the ending or an untouched validity', async () => {
      ShortLinksAPI.update.mockResolvedValue(saved({ title: 'Outro nome' }));
      const wrapper = await show(link);

      await type(wrapper, 'short-link-name', ' Outro nome ');
      await submit(wrapper);

      expect(ShortLinksAPI.create).not.toHaveBeenCalled();
      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      const [id, data] = ShortLinksAPI.update.mock.calls[0];
      expect(id).toBe(5);
      expect(Object.keys(data).sort()).toEqual(
        ['destination_url', 'title', ...TAGS].sort()
      );
      expect(data).toEqual({
        destination_url: DESTINATION,
        title: 'Outro nome',
        utm_campaign: 'inverno',
        utm_source: 'instagram',
        utm_medium: '',
        utm_term: '',
        utm_content: '',
      });
      expect(wrapper.emitted('saved')).toEqual([
        [{ link: aLink({ title: 'Outro nome' }), isNew: false }],
      ]);
      expect(byId(wrapper, 'dialog').exists()).toBe(false);
    });

    it('sends the new validity, or an empty one when it was taken off', async () => {
      const wrapper = await show(link);

      await type(wrapper, 'short-link-expires', '2099-06-01T08:30');
      await submit(wrapper);

      expect(ShortLinksAPI.update.mock.calls[0][1].expires_at).toBe(
        new Date('2099-06-01T08:30').toISOString()
      );

      wrapper.vm.open(link);
      await flushPromises();
      await byId(wrapper, 'short-link-expires-clear').trigger('click');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(2);
      expect(ShortLinksAPI.update.mock.calls[1][1].expires_at).toBe('');
    });

    it('sends the new limit of clicks, or none when it was taken off', async () => {
      const wrapper = await show(link);

      await type(wrapper, LIMIT, '800');
      await submit(wrapper);

      expect(ShortLinksAPI.update.mock.calls[0][1].max_clicks).toBe(800);
      expect('expires_at' in ShortLinksAPI.update.mock.calls[0][1]).toBe(false);

      wrapper.vm.open(link);
      await flushPromises();
      await type(wrapper, LIMIT, '');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(2);
      expect(ShortLinksAPI.update.mock.calls[1][1].max_clicks).toBeNull();

      // The same number written in another way is not a change.
      wrapper.vm.open(link);
      await flushPromises();
      await type(wrapper, LIMIT, '0500');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(3);
      expect('max_clicks' in ShortLinksAPI.update.mock.calls[2][1]).toBe(false);
    });

    it.each([
      [1, 'Este link já tem 1 clique.'],
      [1234, 'Este link já tem 1.234 cliques.'],
    ])(
      'tells that the link has %i clicks, and takes only a limit above them',
      async (count, soFar) => {
        const wrapper = await show(aLink({ clicks_count: count }));

        expect(under(wrapper, LIMIT).text()).toBe(
          `${TEXTS.limitHint} ${soFar}`
        );

        await type(wrapper, LIMIT, String(count));
        await submit(wrapper);

        expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitReached);
        expect(isRefused(wrapper, LIMIT)).toBe(true);
        expect(ShortLinksAPI.update).not.toHaveBeenCalled();

        await type(wrapper, LIMIT, String(count + 1));
        await submit(wrapper);

        expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
        expect(ShortLinksAPI.update.mock.calls[0][1].max_clicks).toBe(
          count + 1
        );
      }
    );

    it('keeps a limit that was reached, but does not take another one that is', async () => {
      const reached = aLink({
        state: 'limit_reached',
        clicks_count: 100,
        max_clicks: 100,
      });
      const wrapper = await show(reached);
      expect(valueOf(wrapper, LIMIT)).toBe('100');
      expect(isRefused(wrapper, LIMIT)).toBe(false);

      await type(wrapper, 'short-link-name', 'Outro nome');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect('max_clicks' in ShortLinksAPI.update.mock.calls[0][1]).toBe(false);

      wrapper.vm.open(reached);
      await flushPromises();
      await type(wrapper, LIMIT, '90');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitReached);

      await type(wrapper, LIMIT, '101');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(2);
      expect(ShortLinksAPI.update.mock.calls[1][1].max_clicks).toBe(101);
    });

    it('keeps a validity that has passed, but does not take another one that has', async () => {
      const expired = aLink({ state: 'expired', expires_at: seconds(BEHIND) });
      const wrapper = await show(expired);
      expect(valueOf(wrapper, 'short-link-expires')).toBe(BEHIND);

      await type(wrapper, 'short-link-name', 'Outro nome');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect('expires_at' in ShortLinksAPI.update.mock.calls[0][1]).toBe(false);

      wrapper.vm.open(expired);
      await flushPromises();
      await type(wrapper, 'short-link-expires', '2021-01-01T10:00');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect(under(wrapper, 'short-link-expires').text()).toBe(
        TEXTS.expiresPast
      );
    });

    it('does not complain of the ending, which is not in the form', async () => {
      // The ending is checked when the link is made, and never sent again.
      const wrapper = await show(aLink({ slug: 'ab' }));

      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect('slug' in ShortLinksAPI.update.mock.calls[0][1]).toBe(false);
    });
  });

  describe('when the server refuses', () => {
    const fill = async wrapper => {
      await type(wrapper, 'short-link-destination', DESTINATION);
      await type(wrapper, 'short-link-ending', 'promo');
      await type(wrapper, 'short-link-expires', AHEAD);
    };

    it('puts the reason under the field it is about, until that field changes', async () => {
      const message = 'Final do link já está em uso. Escolha outro.';
      ShortLinksAPI.create.mockRejectedValueOnce(
        refusal({ message, attributes: ['slug'] })
      );
      const wrapper = await show();

      await fill(wrapper);
      await submit(wrapper);

      expect(under(wrapper, 'short-link-ending').text()).toBe(message);
      expect(isRefused(wrapper, 'short-link-ending')).toBe(true);
      expect(isRefused(wrapper, 'short-link-destination')).toBe(false);
      expect(byId(wrapper, 'short-link-error').exists()).toBe(false);
      expect(byId(wrapper, 'dialog').exists()).toBe(true);
      expect(wrapper.emitted('saved')).toBeUndefined();
      expect(
        byId(wrapper, 'dialog-confirm').attributes('data-loading')
      ).toBeUndefined();

      // Another field changing does not take the reason away.
      await type(wrapper, 'short-link-name', 'Promoção');
      expect(under(wrapper, 'short-link-ending').text()).toBe(message);

      await type(wrapper, 'short-link-ending', 'promo-2');
      expect(isRefused(wrapper, 'short-link-ending')).toBe(false);
      expect(wrapper.text()).not.toContain(message);

      await submit(wrapper);

      expect(ShortLinksAPI.create).toHaveBeenCalledTimes(2);
      expect(ShortLinksAPI.create.mock.calls[1][0].slug).toBe('promo-2');
      expect(wrapper.emitted('saved')).toHaveLength(1);
    });

    it('puts a refusal of the validity under the validity', async () => {
      const message = 'Validade precisa ser uma data e hora futuras.';
      ShortLinksAPI.create.mockRejectedValue(
        refusal({ message, attributes: ['expires_at'] })
      );
      const wrapper = await show();

      await fill(wrapper);
      await submit(wrapper);

      expect(under(wrapper, 'short-link-expires').text()).toBe(message);
      expect(isRefused(wrapper, 'short-link-expires')).toBe(true);
      expect(byId(wrapper, 'short-link-error').exists()).toBe(false);

      await byId(wrapper, 'short-link-expires-clear').trigger('click');

      expect(isRefused(wrapper, 'short-link-expires')).toBe(false);
      expect(wrapper.text()).not.toContain(message);
    });

    it('puts a refusal of the limit of clicks under the limit', async () => {
      const message =
        'O limite de cliques precisa ser maior que os cliques que o link já tem.';
      ShortLinksAPI.update.mockRejectedValueOnce(
        refusal({ message, attributes: ['max_clicks'] })
      );
      // Clicks that came after the list was loaded: only the server knows.
      const wrapper = await show(aLink({ clicks_count: 3 }));

      await type(wrapper, LIMIT, '5');
      await submit(wrapper);

      expect(under(wrapper, LIMIT).text()).toBe(message);
      expect(isRefused(wrapper, LIMIT)).toBe(true);
      expect(byId(wrapper, 'short-link-error').exists()).toBe(false);
      expect(wrapper.emitted('saved')).toBeUndefined();

      await type(wrapper, LIMIT, '50');

      expect(isRefused(wrapper, LIMIT)).toBe(false);
      expect(wrapper.text()).not.toContain(message);

      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(2);
      expect(ShortLinksAPI.update.mock.calls[1][1].max_clicks).toBe(50);
      expect(wrapper.emitted('saved')).toHaveLength(1);
    });

    it('puts over the buttons a reason that is not about a field of the form', async () => {
      const message = 'Esta conta chegou ao limite de links curtos.';
      ShortLinksAPI.create.mockRejectedValue(
        refusal({ message, attributes: ['base'] })
      );
      const wrapper = await show();

      await fill(wrapper);
      await submit(wrapper);

      const error = byId(wrapper, 'short-link-error');
      expect(error.text()).toBe(message);
      expect(error.attributes('role')).toBe('alert');
      expect(wrapper.findAll('[data-refused]')).toHaveLength(1);
      expect(under(wrapper, 'short-link-destination').text()).toBe(
        TEXTS.destinationHint
      );
      expect(byId(wrapper, 'dialog').exists()).toBe(true);
    });

    it('marks every field of a reason that is about more than one', async () => {
      const message = 'O destino não pode ser o próprio link curto.';
      ShortLinksAPI.create.mockRejectedValue(
        refusal({ message, attributes: ['destination_url', 'slug'] })
      );
      const wrapper = await show();

      await fill(wrapper);
      await submit(wrapper);

      expect(byId(wrapper, 'short-link-error').text()).toBe(message);
      expect(isRefused(wrapper, 'short-link-destination')).toBe(true);
      expect(isRefused(wrapper, 'short-link-ending')).toBe(true);
      expect(isRefused(wrapper, 'short-link-name')).toBe(false);
      // The reason is written once, over the buttons.
      expect(under(wrapper, 'short-link-destination').exists()).toBe(false);
      expect(under(wrapper, 'short-link-ending').exists()).toBe(false);

      await type(wrapper, 'short-link-destination', `${DESTINATION}/outra`);

      expect(byId(wrapper, 'short-link-error').exists()).toBe(false);
      expect(isRefused(wrapper, 'short-link-ending')).toBe(false);
      expect(under(wrapper, 'short-link-destination').text()).toBe(
        TEXTS.destinationHint
      );
    });

    it('explains a failure without an answer and lets the person try again', async () => {
      ShortLinksAPI.create.mockRejectedValueOnce(new Error('network'));
      const wrapper = await show();

      await fill(wrapper);
      await submit(wrapper);

      expect(byId(wrapper, 'short-link-error').text()).toBe(TEXTS.error);
      expect(wrapper.emitted('saved')).toBeUndefined();
      expect(valueOf(wrapper, 'short-link-destination')).toBe(DESTINATION);

      await submit(wrapper);

      expect(byId(wrapper, 'dialog').exists()).toBe(false);
      expect(wrapper.emitted('saved')).toHaveLength(1);
    });

    it('shows the refusal of a change in a link already made', async () => {
      const message = 'Endereço de destino precisa começar com http ou https.';
      ShortLinksAPI.update.mockRejectedValue(
        refusal({ message, attributes: ['destination_url'] })
      );
      const wrapper = await show(aLink());

      await type(wrapper, 'short-link-destination', 'ftp://exemplo.com');
      await submit(wrapper);

      expect(under(wrapper, 'short-link-destination').text()).toBe(message);
      expect(isRefused(wrapper, 'short-link-destination')).toBe(true);
      expect(wrapper.emitted('saved')).toBeUndefined();
    });
  });

  it('does not save twice while the first answer is on its way', async () => {
    const request = pending();
    ShortLinksAPI.create.mockReturnValue(request.promise);
    const wrapper = await show();

    await type(wrapper, 'short-link-destination', DESTINATION);
    await wrapper.get('form').trigger('submit');
    await wrapper.get('form').trigger('submit');

    expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
    expect(byId(wrapper, 'dialog-confirm').attributes('data-loading')).toBe('');

    request.answer(saved());
    await flushPromises();

    expect(wrapper.emitted('saved')).toHaveLength(1);
  });

  it('starts clean each time it opens', async () => {
    ShortLinksAPI.create.mockRejectedValue(
      refusal({ message: 'Recusado.', attributes: ['base'] })
    );
    const wrapper = await show();

    await type(wrapper, 'short-link-destination', DESTINATION);
    await type(wrapper, 'short-link-name', 'Promoção');
    await type(wrapper, 'short-link-ending', 'promo');
    await type(wrapper, 'short-link-expires', AHEAD);
    await type(wrapper, LIMIT, '40');
    await openCampaign(wrapper);
    await type(wrapper, 'short-link-utm_campaign', 'inverno');
    await submit(wrapper);
    expect(byId(wrapper, 'short-link-error').exists()).toBe(true);
    await byId(wrapper, 'dialog-cancel').trigger('click');
    expect(byId(wrapper, 'dialog').exists()).toBe(false);

    wrapper.vm.open();
    await flushPromises();

    expect(
      ['destination', 'name', 'ending', 'expires', 'max-clicks'].map(name =>
        valueOf(wrapper, `short-link-${name}`)
      )
    ).toEqual(['', '', '', '', '']);
    expect(byId(wrapper, 'short-link-campaign').exists()).toBe(false);
    expect(byId(wrapper, 'short-link-error').exists()).toBe(false);
    expect(wrapper.find('[data-refused]').exists()).toBe(false);
    expect(ShortLinksAPI.campaigns).toHaveBeenCalledTimes(2);

    await openCampaign(wrapper);
    expect(valueOf(wrapper, 'short-link-utm_campaign')).toBe('');
  });

  it('goes from a link being changed to a new one', async () => {
    const wrapper = await show(
      aLink({ utm_campaign: 'inverno', clicks_count: 9, max_clicks: 40 })
    );
    await byId(wrapper, 'dialog-cancel').trigger('click');

    wrapper.vm.open();
    await flushPromises();

    expect(byId(wrapper, 'dialog-title').text()).toBe('Novo link curto');
    expect(valueOf(wrapper, 'short-link-destination')).toBe('');
    expect(valueOf(wrapper, 'short-link-ending')).toBe('');
    expect(valueOf(wrapper, LIMIT)).toBe('');
    expect(under(wrapper, LIMIT).text()).toBe(TEXTS.limitHint);
    expect(byId(wrapper, 'short-link-address').exists()).toBe(false);
    expect(byId(wrapper, 'short-link-campaign').exists()).toBe(false);

    await type(wrapper, 'short-link-destination', DESTINATION);
    await submit(wrapper);

    expect(ShortLinksAPI.update).not.toHaveBeenCalled();
    expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
  });

  it('shows no address while the installation has not told its own', async () => {
    speak();
    const wrapper = mount(ShortLinkFormDialog, {
      global: { stubs: { Dialog: DialogStub } },
    });
    wrapper.vm.open();
    await flushPromises();

    await type(wrapper, 'short-link-ending', 'promo');

    expect(byId(wrapper, 'short-link-address').exists()).toBe(false);
  });

  it('has its texts in English', async () => {
    const wrapper = await show(null, 'en');

    expect(byId(wrapper, 'dialog-title').text()).toBe('New short link');
    expect(byId(wrapper, 'dialog-confirm').text()).toBe('Create link');
    expect(byId(wrapper, 'short-link-campaign-open').text()).toBe(
      'Add a campaign'
    );

    await submit(wrapper);

    expect(under(wrapper, 'short-link-destination').text()).toBe(
      'Enter the address the link should open.'
    );
  });

  it('has the texts of the limit of clicks in English', async () => {
    const wrapper = await show(aLink({ clicks_count: 1234 }), 'en');

    expect(box(wrapper, LIMIT).get('label').text()).toBe(
      'Click limit (optional)'
    );
    expect(field(wrapper, LIMIT).attributes('placeholder')).toBe('E.g.: 100');
    expect(under(wrapper, LIMIT).text()).toBe(
      'The link stops opening when it reaches this total of clicks. Previews and robots do not count. Left blank, there is no limit. This link has 1,234 clicks so far.'
    );

    await type(wrapper, LIMIT, '0');
    await submit(wrapper);

    expect(under(wrapper, LIMIT).text()).toBe(
      'The limit must be a number from 1 to 1,000,000,000.'
    );

    await type(wrapper, LIMIT, '1234');
    await submit(wrapper);

    expect(under(wrapper, LIMIT).text()).toBe(
      'The limit must be above the clicks the link already has.'
    );
    expect(ShortLinksAPI.update).not.toHaveBeenCalled();
  });
});
