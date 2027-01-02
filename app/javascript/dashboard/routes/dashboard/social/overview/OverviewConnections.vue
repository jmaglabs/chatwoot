<script setup>
// The profiles behind the numbers and whether each one still answers, with
// the way to connect it again. Below, in a quiet line each, what an
// administrator could still connect. Without any profile, it says so in
// place of a wall of empty blocks.
import { computed, ref } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import ReconnectButton from '../components/ReconnectButton.vue';
import { NETWORK_ICONS } from '../networks';

const props = defineProps({
  connections: { type: Array, required: true },
  missing: { type: Array, default: () => [] },
});
const emit = defineEmits(['reconnected']);

const { t } = useI18n();
const { checkPermissions } = usePolicy();
const { wayTo } = useRouteAccess();

const ADS_ICON = 'i-lucide-megaphone';
// Where what is not an inbox is connected again.
const SETTINGS = {
  google: 'google_business_settings',
  meta_ads: 'meta_capi_settings',
  google_ads: 'google_ads_settings',
};

const isAdmin = computed(() => checkPermissions(['administrator']));

// "Connections to reconnect", at the top of the page, brings the person here.
const root = ref(null);
const show = () => {
  root.value?.scrollIntoView?.({ block: 'start' });
  root.value?.focus({ preventScroll: true });
};
defineExpose({ show });

const rows = computed(() =>
  props.connections.map(item => {
    const isInbox = item.kind === 'inbox';
    const works = item.state === 'ok';
    return {
      key: `${item.kind}-${item.id}`,
      icon: NETWORK_ICONS[item.network] || ADS_ICON,
      // An inbox also tells the account behind it: "Shop (@shop)".
      name: isInbox ? item.label : item.name,
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      kind: t(
        `SOCIAL_OVERVIEW.CONNECTIONS.KINDS.${item.network.toUpperCase()}`
      ),
      works,
      inbox:
        !works && isInbox && isAdmin.value
          ? { id: item.id, network: item.network }
          : null,
      to: !works && !isInbox ? wayTo(SETTINGS[item.network]) : null,
    };
  })
);

const newInbox = channel =>
  wayTo('settings_inboxes_page_channel', {}, { sub_page: channel });

const OFFERS = {
  instagram: () => ({
    text: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.INSTAGRAM.TEXT'),
    links: [
      {
        label: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.INSTAGRAM.ACTION'),
        to: newInbox('instagram'),
      },
    ],
  }),
  facebook: () => ({
    text: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.FACEBOOK.TEXT'),
    links: [
      {
        label: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.FACEBOOK.ACTION'),
        to: newInbox('facebook'),
      },
    ],
  }),
  google: () => ({
    text: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.GOOGLE.TEXT'),
    links: [
      {
        label: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.GOOGLE.ACTION'),
        to: wayTo(SETTINGS.google),
      },
    ],
  }),
  ads: () => ({
    text: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.ADS.TEXT'),
    links: [
      {
        label: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.ADS.META'),
        to: wayTo(SETTINGS.meta_ads),
      },
      {
        label: t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.ADS.GOOGLE'),
        to: wayTo(SETTINGS.google_ads),
      },
    ],
  }),
};

// Only what the person can really open: an offer without a way is dropped.
const offers = computed(() =>
  props.missing
    .filter(key => OFFERS[key])
    .map(key => {
      const offer = OFFERS[key]();
      return { key, ...offer, links: offer.links.filter(link => link.to) };
    })
    .filter(offer => offer.links.length)
);
</script>

<template>
  <section
    ref="root"
    tabindex="-1"
    class="flex flex-col min-w-0 gap-3 focus:outline-none"
    data-connections
  >
    <h2 class="m-0 text-xs font-medium tracking-wide uppercase text-n-slate-10">
      {{ t('SOCIAL_OVERVIEW.CONNECTIONS.TITLE') }}
    </h2>
    <ul
      v-if="rows.length"
      class="flex flex-col p-0 m-0 list-none divide-y rounded-xl divide-n-weak bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    >
      <li
        v-for="row in rows"
        :key="row.key"
        class="flex items-start min-w-0 gap-3 p-3"
        :data-connection="row.key"
      >
        <span
          class="flex-shrink-0 mt-0.5 size-5 text-n-slate-11"
          :class="row.icon"
          aria-hidden="true"
        />
        <div class="flex flex-wrap items-center flex-1 min-w-0 gap-x-4 gap-y-2">
          <div class="flex flex-col flex-1 min-w-0 basis-40">
            <span class="text-sm font-medium break-words text-n-slate-12">
              {{ row.name }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ row.kind }}
            </span>
          </div>
          <div class="flex flex-wrap items-center min-w-0 gap-x-3 gap-y-2">
            <span
              v-if="row.works"
              class="inline-flex items-center gap-1 text-xs font-medium text-n-teal-11"
              data-connection-state="ok"
            >
              <span class="flex-shrink-0 i-lucide-circle-check size-3.5" />
              {{ t('SOCIAL_OVERVIEW.CONNECTIONS.OK') }}
            </span>
            <template v-else>
              <span
                class="inline-flex items-center gap-1 text-xs font-medium text-n-ruby-11"
                data-connection-state="reconnect"
              >
                <span class="flex-shrink-0 i-lucide-triangle-alert size-3.5" />
                {{ t('SOCIAL_OVERVIEW.CONNECTIONS.RECONNECT') }}
              </span>
              <ReconnectButton
                v-if="row.inbox"
                :connection="row.inbox"
                @reconnected="emit('reconnected')"
              />
              <RouterLink
                v-else-if="row.to"
                :to="row.to"
                class="text-xs font-medium text-n-brand hover:underline"
                data-connection-open
              >
                {{ t('SOCIAL_OVERVIEW.CONNECTIONS.OPEN') }}
              </RouterLink>
              <span
                v-else-if="!isAdmin"
                class="min-w-0 text-xs break-words text-n-slate-11"
              >
                {{ t('SOCIAL_OVERVIEW.CONNECTIONS.ASK_ADMIN') }}
              </span>
            </template>
          </div>
        </div>
      </li>
    </ul>
    <div
      v-else
      class="flex flex-col min-w-0 gap-1 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      data-connections-empty
    >
      <p class="m-0 text-sm font-medium break-words text-n-slate-12">
        {{ t('SOCIAL_OVERVIEW.CONNECTIONS.EMPTY.TITLE') }}
      </p>
      <p class="m-0 text-sm break-words text-n-slate-11">
        {{
          isAdmin
            ? t('SOCIAL_OVERVIEW.CONNECTIONS.EMPTY.TEXT')
            : t('SOCIAL_OVERVIEW.CONNECTIONS.EMPTY.ASK_ADMIN')
        }}
      </p>
    </div>
    <div
      v-if="offers.length"
      class="flex flex-col min-w-0 gap-2"
      data-connection-offers
    >
      <h3 v-if="rows.length" class="m-0 text-sm font-medium text-n-slate-12">
        {{ t('SOCIAL_OVERVIEW.CONNECTIONS.MISSING.TITLE') }}
      </h3>
      <ul class="flex flex-col gap-2 p-0 m-0 list-none">
        <li
          v-for="offer in offers"
          :key="offer.key"
          class="flex flex-wrap items-baseline min-w-0 text-sm gap-x-3 gap-y-1"
          :data-connection-offer="offer.key"
        >
          <span class="min-w-0 break-words text-n-slate-11">
            {{ offer.text }}
          </span>
          <RouterLink
            v-for="link in offer.links"
            :key="link.label"
            :to="link.to"
            class="font-medium text-n-brand hover:underline"
          >
            {{ link.label }}
          </RouterLink>
        </li>
      </ul>
    </div>
  </section>
</template>
