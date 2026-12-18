<script setup>
// Meta ad accounts whose cost the CRM > Ads page shows. The list comes live
// from Meta; nothing is read until the administrator saves a choice.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  ads: { type: Object, required: true },
  tokenConfigured: { type: Boolean, default: false },
  tokenStatus: { type: String, default: 'missing' },
  formatDate: { type: Function, required: true },
});
const emit = defineEmits(['saved']);

const { t } = useI18n();

const choices = ref(null);
const selected = ref([]);
const busy = ref('');
const error = ref('');

const accounts = computed(() => props.ads.accounts || []);

// What has to be fixed before ad accounts can be chosen.
const blocker = computed(() => {
  if (!props.tokenConfigured) return 'NO_TOKEN';
  if (props.tokenStatus === 'invalid') return 'TOKEN_REFUSED';
  return props.ads.permission === 'missing' ? 'NO_PERMISSION' : '';
});

const details = account =>
  [account.external_id, account.currency, account.time_zone]
    .filter(Boolean)
    .join(' · ');

const statusText = account => {
  if (account.status === 'waiting' && account.retry_at) {
    return t('META_CAPI.ADS.STATUSES.waiting', {
      date: props.formatDate(account.retry_at),
    });
  }
  if (account.status === 'ok' && !account.history_loaded) {
    return t('META_CAPI.ADS.STATUSES.loading_history');
  }
  return t(`META_CAPI.ADS.STATUSES.${account.status}`);
};

const request = async (key, action) => {
  if (busy.value) return;
  busy.value = key;
  error.value = '';
  try {
    await action();
  } catch (e) {
    error.value = e?.response?.data?.message || t('META_CAPI.SAVE_ERROR');
  } finally {
    busy.value = '';
  }
};

// Accounts already chosen that Meta no longer lists stay in the list, so they
// can be unchecked.
const openChoices = () =>
  request('load', async () => {
    const { data } = await MetaCapiAPI.getAdAccounts();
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
    const { data } = await MetaCapiAPI.saveAdAccounts(selected.value);
    choices.value = null;
    emit('saved', data);
    useAlert(t('META_CAPI.SAVED'));
  });
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
    data-testid="meta-ads"
  >
    <div class="flex flex-col gap-1">
      <h3 class="text-heading-2 text-n-slate-12 mb-0">
        {{ t('META_CAPI.ADS.TITLE') }}
      </h3>
      <p class="text-body-main text-n-slate-11 mb-0">
        {{ t('META_CAPI.ADS.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="blocker"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="meta-ads-blocker"
    >
      {{
        t(`META_CAPI.ADS.BLOCKERS.${blocker}`, {
          permission: ads.required_permission,
        })
      }}
    </p>

    <template v-if="!choices">
      <p
        v-if="!accounts.length"
        class="text-body-main text-n-slate-11 mb-0"
        data-testid="meta-ads-empty"
      >
        {{ t('META_CAPI.ADS.EMPTY') }}
      </p>
      <div
        v-for="account in accounts"
        :key="account.external_id"
        class="flex flex-col gap-1 rounded-lg bg-n-alpha-1 p-3 min-w-0"
        :data-testid="`meta-ad-account-${account.external_id}`"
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
              ? t('META_CAPI.ADS.LAST_SYNC', {
                  date: formatDate(account.last_synced_at),
                })
              : t('META_CAPI.ADS.NEVER_SYNCED')
          }}
        </span>
      </div>
      <div>
        <NextButton
          data-testid="meta-ads-choose"
          :label="t('META_CAPI.ADS.CHOOSE')"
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
      data-testid="meta-ads-form"
      @submit.prevent="save"
    >
      <p v-if="!choices.length" class="text-body-main text-n-slate-11 mb-0">
        {{ t('META_CAPI.ADS.NONE_FOUND') }}
      </p>
      <label
        v-for="item in choices"
        :key="item.external_id"
        class="flex items-start gap-3 rounded-lg bg-n-alpha-1 p-3 cursor-pointer"
        :data-testid="`meta-ads-option-${item.external_id}`"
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
            {{
              item.gone
                ? t('META_CAPI.ADS.GONE')
                : t('META_CAPI.ADS.NOT_ACTIVE')
            }}
          </span>
        </span>
      </label>
      <p class="text-label-small text-n-slate-11 mb-0">
        {{ t('META_CAPI.ADS.SAVE_HELP') }}
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          v-if="choices.length"
          type="submit"
          data-testid="meta-ads-save"
          :label="t('META_CAPI.ADS.SAVE')"
          :is-loading="busy === 'save'"
          :disabled="!!busy"
        />
        <NextButton
          type="button"
          data-testid="meta-ads-cancel"
          :label="t('META_CAPI.TOKEN.CANCEL')"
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
      data-testid="meta-ads-error"
    >
      {{ error }}
    </p>
  </section>
</template>
