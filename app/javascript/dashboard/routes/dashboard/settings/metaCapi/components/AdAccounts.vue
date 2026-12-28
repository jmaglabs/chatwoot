<script setup>
// Ad accounts of a platform (Meta or Google Ads) whose cost the CRM > Ads page
// shows. The list comes live from the platform; nothing is read until the
// administrator saves a choice.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import InstagramAdsLogin from './InstagramAdsLogin.vue';

const props = defineProps({
  platform: {
    type: String,
    default: 'meta',
    validator: value => ['meta', 'google'].includes(value),
  },
  ads: { type: Object, required: true },
  tokenConfigured: { type: Boolean, default: false },
  tokenStatus: { type: String, default: 'missing' },
  formatDate: { type: Function, required: true },
});
const emit = defineEmits(['saved']);

const { t } = useI18n();

const isGoogle = computed(() => props.platform === 'google');
const api = computed(() => (isGoogle.value ? GoogleAdsAPI : MetaCapiAPI));
const text = (key, params = {}) =>
  t(`${isGoogle.value ? 'GOOGLE_ADS' : 'META_CAPI'}.${key}`, params);

const choices = ref(null);
const selected = ref([]);
const busy = ref('');
const error = ref('');

const accounts = computed(() => props.ads.accounts || []);

// Meta only: the Instagram login reads the ads when no pasted token does.
const login = computed(() => props.ads.login || null);

// What has to be fixed before ad accounts can be chosen.
const blocker = computed(() => {
  if (login.value) return login.value.status === 'ok' ? '' : 'LOGIN';
  if (!props.tokenConfigured) return 'NO_TOKEN';
  if (props.tokenStatus === 'invalid') return 'TOKEN_REFUSED';
  return props.ads.permission === 'missing' ? 'NO_PERMISSION' : '';
});

// Meta refused, lists no account or hides a chosen one: the login may lack access.
const offerReconnect = computed(
  () =>
    !!error.value ||
    choices.value?.length === 0 ||
    !!choices.value?.some(item => item.gone)
);

const details = account =>
  [account.external_id, account.currency, account.time_zone]
    .filter(Boolean)
    .join(' · ');

const statusText = account => {
  if (account.status === 'waiting' && account.retry_at) {
    return text('ADS.STATUSES.waiting', {
      date: props.formatDate(account.retry_at),
    });
  }
  if (account.status === 'ok' && !account.history_loaded) {
    return text('ADS.STATUSES.loading_history');
  }
  return text(`ADS.STATUSES.${account.status}`);
};

const request = async (key, action) => {
  if (busy.value) return;
  busy.value = key;
  error.value = '';
  try {
    await action();
  } catch (e) {
    error.value = e?.response?.data?.message || text('SAVE_ERROR');
  } finally {
    busy.value = '';
  }
};

// Accounts already chosen that the platform no longer lists stay in the list,
// so they can be unchecked.
const openChoices = () =>
  request('load', async () => {
    const { data } = await api.value.getAdAccounts();
    const listed = data.ad_accounts || [];
    const ids = listed.map(item => item.external_id);
    const gone = accounts.value.filter(item => !ids.includes(item.external_id));
    choices.value = [...listed, ...gone.map(item => ({ ...item, gone: true }))];
    selected.value = accounts.value.map(item => item.external_id);
  });

const closeChoices = () => {
  choices.value = null;
  error.value = '';
};

const toggle = (id, checked) => {
  selected.value = checked
    ? [...selected.value, id]
    : selected.value.filter(item => item !== id);
};

const save = () =>
  request('save', async () => {
    const { data } = await api.value.saveAdAccounts(selected.value);
    choices.value = null;
    emit('saved', data);
    useAlert(text('SAVED'));
  });
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
    :data-testid="`${platform}-ads`"
  >
    <div class="flex flex-col gap-1">
      <h3 class="text-heading-2 text-n-slate-12 mb-0">
        {{ text('ADS.TITLE') }}
      </h3>
      <p class="text-body-main text-n-slate-11 mb-0">
        {{ text('ADS.DESCRIPTION') }}
      </p>
    </div>

    <InstagramAdsLogin
      v-if="login"
      :login="login"
      :permission="ads.required_permission"
      :offer-reconnect="offerReconnect"
      @checked="data => emit('saved', data)"
    />
    <p
      v-else-if="blocker"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      :data-testid="`${platform}-ads-blocker`"
    >
      {{
        text(`ADS.BLOCKERS.${blocker}`, {
          permission: ads.required_permission,
        })
      }}
    </p>

    <template v-if="!choices || blocker">
      <p
        v-if="!accounts.length"
        class="text-body-main text-n-slate-11 mb-0"
        :data-testid="`${platform}-ads-empty`"
      >
        {{ text('ADS.EMPTY') }}
      </p>
      <div
        v-for="account in accounts"
        :key="account.external_id"
        class="flex flex-col gap-1 rounded-lg bg-n-alpha-1 p-3 min-w-0"
        :data-testid="`${platform}-ad-account-${account.external_id}`"
      >
        <span class="text-heading-3 text-n-slate-12 break-words">
          {{ account.name || account.external_id }}
        </span>
        <span class="text-label-small text-n-slate-11 break-words">
          {{ details(account) }}
        </span>
        <span
          class="text-body-main break-words"
          :class="
            account.status === 'access_lost'
              ? 'text-n-ruby-11'
              : 'text-n-slate-11'
          "
        >
          {{ statusText(account) }}
        </span>
        <span
          v-if="account.error"
          class="text-label-small text-n-slate-11 break-words"
        >
          {{ account.error }}
        </span>
        <span class="text-body-main text-n-slate-11 break-words">
          {{
            account.last_synced_at
              ? text('ADS.LAST_SYNC', {
                  date: formatDate(account.last_synced_at),
                })
              : text('ADS.NEVER_SYNCED')
          }}
        </span>
      </div>
      <div>
        <NextButton
          :data-testid="`${platform}-ads-choose`"
          :label="text('ADS.CHOOSE')"
          slate
          faded
          :is-loading="busy === 'load'"
          :disabled="!!busy || !!blocker"
          @click="openChoices"
        />
      </div>
    </template>

    <form
      v-else
      class="flex flex-col gap-3"
      :data-testid="`${platform}-ads-form`"
      @submit.prevent="save"
    >
      <p v-if="!choices.length" class="text-body-main text-n-slate-11 mb-0">
        {{ text(login ? 'ADS.LOGIN.NONE_FOUND' : 'ADS.NONE_FOUND') }}
      </p>
      <label
        v-for="item in choices"
        :key="item.external_id"
        class="flex items-start gap-3 rounded-lg bg-n-alpha-1 p-3 cursor-pointer"
        :data-testid="`${platform}-ads-option-${item.external_id}`"
      >
        <Checkbox
          class="flex-shrink-0 mt-0.5"
          :model-value="selected.includes(item.external_id)"
          :disabled="!!busy"
          @update:model-value="value => toggle(item.external_id, value)"
        />
        <span class="flex flex-col gap-1 min-w-0">
          <span class="text-heading-3 text-n-slate-12 break-words">
            {{ item.name || item.external_id }}
          </span>
          <span class="text-label-small text-n-slate-11 break-words">
            {{ details(item) }}
          </span>
          <span
            v-if="item.gone || !item.active"
            class="text-label-small text-n-amber-11 break-words"
          >
            {{ item.gone ? text('ADS.GONE') : text('ADS.NOT_ACTIVE') }}
          </span>
        </span>
      </label>
      <p class="text-label-small text-n-slate-11 mb-0">
        {{ text('ADS.SAVE_HELP') }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          v-if="choices.length"
          type="submit"
          :data-testid="`${platform}-ads-save`"
          :label="text('ADS.SAVE')"
          :is-loading="busy === 'save'"
          :disabled="!!busy"
        />
        <NextButton
          type="button"
          :data-testid="`${platform}-ads-cancel`"
          :label="text('ADS.CANCEL')"
          slate
          ghost
          :disabled="!!busy"
          @click="closeChoices"
        />
      </div>
    </form>

    <p
      v-if="error"
      role="alert"
      class="text-body-main text-n-ruby-11 mb-0 break-words"
      :data-testid="`${platform}-ads-error`"
    >
      {{ error }}
    </p>
  </section>
</template>
