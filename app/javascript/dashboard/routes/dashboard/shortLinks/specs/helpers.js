// What the specs of the short links share: the texts of the screens, a router
// with the three of them and the pieces that need a browser, in a simple form.
import { config } from '@vue/test-utils';
import FloatingVue from 'floating-vue';
import { createI18n } from 'vue-i18n';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import enLinks from 'dashboard/i18n/locale/en/shortLinks.json';
import enListing from 'dashboard/i18n/locale/en/listing.json';
import enSections from 'dashboard/i18n/locale/en/reportSections.json';
import ptLinks from 'dashboard/i18n/locale/pt_BR/shortLinks.json';
import ptListing from 'dashboard/i18n/locale/pt_BR/listing.json';
import ptSections from 'dashboard/i18n/locale/pt_BR/reportSections.json';
import { SHORT_LINK_ROUTES } from '../shortLinks.routes';

export const LINKS_BASE = 'https://links.exemplo.com';
export const LIST_PATH = '/app/accounts/1/short-links';
export const REPORT_PATH = '/app/accounts/1/short-links/report';
export const CAMPAIGNS_PATH = '/app/accounts/1/short-links/campaigns';

// Only the texts these screens use: the whole set is 2,500 files. As with
// withFullI18n, they take the place of the empty texts of the setup.
const texts = createI18n({
  legacy: false,
  locale: 'pt_BR',
  missingWarn: false,
  fallbackWarn: false,
  messages: {
    en: { ...enLinks, ...enListing, ...enSections },
    pt_BR: { ...ptLinks, ...ptListing, ...ptSections },
  },
});
config.global.plugins = [texts, FloatingVue];

// The language of the screens mounted from here on.
export const speak = (locale = 'pt_BR') => {
  texts.global.locale.value = locale;
};

const screen = { template: '<div />' };

export const linksRouter = async (path = LIST_PATH) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId/short-links',
        name: SHORT_LINK_ROUTES.LIST,
        component: screen,
      },
      {
        path: '/app/accounts/:accountId/short-links/report',
        name: SHORT_LINK_ROUTES.REPORT,
        component: screen,
      },
      {
        path: '/app/accounts/:accountId/short-links/campaigns',
        name: SHORT_LINK_ROUTES.CAMPAIGNS,
        component: screen,
      },
      {
        path: '/app/accounts/:accountId/dashboard',
        name: 'home',
        component: screen,
      },
    ],
  });
  await router.push(path);
  await router.isReady();
  return router;
};

// The screens read the account from the address: the store is only there.
export const linksStore = () => createStore({});

// A short link as the API sends it.
export const aLink = (changes = {}) => ({
  id: 5,
  slug: 'promo',
  short_url: `${LINKS_BASE}/promo`,
  destination_url: 'https://www.exemplo.com/pagina',
  target_url: 'https://www.exemplo.com/pagina',
  title: 'Promoção de inverno',
  active: true,
  state: 'on',
  clicks_count: 0,
  utm_campaign: null,
  utm_source: null,
  utm_medium: null,
  utm_term: null,
  utm_content: null,
  expires_at: null,
  max_clicks: null,
  last_clicked_at: null,
  created_at: 1798804800,
  updated_at: 1798804800,
  created_by: { id: 7, name: 'Ana Exemplo' },
  ...changes,
});

// The Dialog of the app needs <dialog> and showModal(), which the test page
// does not have. Like it, this one shows its content only while open.
export const DialogStub = {
  name: 'Dialog',
  inheritAttrs: false,
  props: {
    type: { type: String, default: 'edit' },
    title: { type: String, default: '' },
    description: { type: String, default: '' },
    confirmButtonLabel: { type: String, default: '' },
    cancelButtonLabel: { type: String, default: '' },
    isLoading: { type: Boolean, default: false },
    showConfirmButton: { type: Boolean, default: true },
  },
  emits: ['confirm', 'close'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      this.isOpen = true;
    },
    close() {
      this.$emit('close');
      this.isOpen = false;
    },
  },
  template: `
    <section v-if="isOpen" data-testid="dialog" :data-type="type">
      <h3 data-testid="dialog-title">{{ title }}</h3>
      <slot name="description">
        <p v-if="description" data-testid="dialog-description">
          {{ description }}
        </p>
      </slot>
      <form @submit.prevent="$emit('confirm')">
        <slot />
        <slot name="footer">
          <button type="button" data-testid="dialog-cancel" @click="close">
            {{ cancelButtonLabel }}
          </button>
          <button
            v-if="showConfirmButton"
            type="submit"
            data-testid="dialog-confirm"
            :data-loading="isLoading ? '' : undefined"
          >
            {{ confirmButtonLabel }}
          </button>
        </slot>
      </form>
    </section>
  `,
};

// The menu of a row opens in a popover over the page: here its items are
// buttons in the row.
export const RowMenuStub = {
  name: 'RowMenu',
  props: {
    items: { type: Array, required: true },
    label: { type: String, required: true },
    disabled: { type: Boolean, default: false },
  },
  emits: ['select'],
  template: `
    <div data-testid="row-menu" :aria-label="label">
      <button
        v-for="item in items"
        :key="item.key"
        type="button"
        :data-menu="item.key"
        :data-danger="item.isDanger ? '' : undefined"
        :disabled="disabled"
        @click="$emit('select', item.key)"
      >
        {{ item.label }}
      </button>
    </div>
  `,
};

// The shell of the screens, without the header of the settings pages.
export const PageStub = {
  name: 'CrmPageLayout',
  inheritAttrs: false,
  props: {
    title: { type: String, default: '' },
    description: { type: String, default: '' },
  },
  template: `
    <div>
      <h1>{{ title }}</h1>
      <p data-testid="page-description">{{ description }}</p>
      <div data-testid="page-actions"><slot name="actions" /></div>
      <main><slot /></main>
    </div>
  `,
};

// What the API client throws when the server refuses.
export const refusal = data =>
  Object.assign(new Error('refused'), { response: { status: 422, data } });

// A request that stays open until the spec answers it.
export const pending = () => {
  const request = {};
  request.promise = new Promise((resolve, reject) => {
    request.answer = resolve;
    request.fail = reject;
  });
  return request;
};

export const byId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
export const allById = (wrapper, id) =>
  wrapper.findAll(`[data-testid="${id}"]`);
// A field of the form: the attributes of Input go to its box and to the input.
export const field = (wrapper, id) => wrapper.get(`input[data-testid="${id}"]`);
export const box = (wrapper, id) => wrapper.get(`div[data-testid="${id}"]`);
export const button = (wrapper, text) =>
  wrapper.findAll('button').find(found => found.text() === text);
