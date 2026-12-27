<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { credentialItems, credentialRoute } from './credentials';

// The keys of one group (ai, voice, web_search, ads) on a page that used to
// keep them: read only, each with Configurado (and the end of the key) or Não
// configurado, and "Leve-me até lá", which opens its card in Integrações.
const props = defineProps({
  // The CRM AI settings endpoint answer, or adsCredentials() for ads.
  data: { type: Object, required: true },
  group: { type: String, required: true },
  // Optional short tag per service id (e.g. Principal, Reserva).
  tags: { type: Object, default: () => ({}) },
});
const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const items = computed(() =>
  credentialItems(props.data, props.group).map(item => {
    const target = credentialRoute(item.group, item.id);
    return { ...item, to: accountScopedRoute(target.name, target.params) };
  })
);

const NOTICES = {
  configured: 'CONFIGURED',
  off: 'OFF',
  refused: 'REFUSED',
};

// A login (Google Ads) has no key: only connected or refused. A key saved
// without its end (older Meta answers) shows only its state.
const stateText = item => {
  if (item.state === 'missing') {
    return t('INTEGRATION_SETTINGS.CREDENTIALS.STATE.MISSING');
  }
  const notice = NOTICES[item.state] || NOTICES.configured;
  if (item.login) {
    return t(`INTEGRATION_SETTINGS.CREDENTIALS.NOTICE.LOGIN_${notice}`);
  }
  if (!item.hint) {
    return t(`INTEGRATION_SETTINGS.CREDENTIALS.NOTICE.NO_HINT_${notice}`);
  }
  if (item.count > 1) {
    return t(`INTEGRATION_SETTINGS.CREDENTIALS.NOTICE.SEVERAL_${notice}`, {
      count: item.count,
    });
  }
  return t(`INTEGRATION_SETTINGS.CREDENTIALS.NOTICE.${notice}`, {
    hint: item.hint,
  });
};

const STATE_COLORS = {
  configured: 'text-n-teal-11',
  off: 'text-n-amber-11',
  refused: 'text-n-ruby-11',
  missing: 'text-n-slate-11',
};
</script>

<template>
  <ul
    class="flex flex-col m-0 list-none divide-y divide-n-weak"
    :data-testid="`credential-status-${group}`"
  >
    <li
      v-for="item in items"
      :key="item.id"
      class="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 p-4 min-w-0"
      :data-testid="`credential-status-${item.id}`"
      :data-state="item.state"
    >
      <div class="flex flex-col gap-0.5 min-w-0">
        <div class="flex flex-wrap items-center gap-2 min-w-0">
          <h4 class="text-heading-3 text-n-slate-12 mb-0 break-words">
            {{ item.name }}
          </h4>
          <span
            v-if="tags[item.id]"
            class="inline-flex rounded-md px-2 py-0.5 text-label-small bg-n-brand/10 text-n-blue-11 whitespace-nowrap"
            data-testid="credential-status-tag"
          >
            {{ tags[item.id] }}
          </span>
        </div>
        <span
          class="text-body-main break-words"
          :class="STATE_COLORS[item.state] || STATE_COLORS.missing"
          data-testid="credential-status-text"
        >
          {{ stateText(item) }}
        </span>
      </div>
      <router-link
        :to="item.to"
        class="inline-flex items-center flex-shrink-0 gap-1 px-3 py-1.5 text-sm font-medium rounded-lg hover:no-underline"
        :class="
          item.state === 'missing'
            ? 'bg-n-brand text-white hover:brightness-110'
            : 'bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3'
        "
        :aria-label="`${t('INTEGRATION_SETTINGS.CREDENTIALS.TAKE_ME')}: ${item.name}`"
        data-testid="credential-status-link"
      >
        {{ t('INTEGRATION_SETTINGS.CREDENTIALS.TAKE_ME') }}
        <span class="i-lucide-arrow-right size-4 rtl:rotate-180" />
      </router-link>
    </li>
  </ul>
</template>
