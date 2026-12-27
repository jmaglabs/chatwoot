<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import NextButton from 'dashboard/components-next/button/Button.vue';
import AiProviderModelFields from '../../crm/aiAgents/components/AiProviderModelFields.vue';
import { aiErrorLabel, formatKeyDate, keyLabel, providerName } from './helpers';

// Configurações da IA > IA principal e reservas: saved keys, each with a model,
// in order. The first is the main AI, used by the Equipe de IA, by the features
// without an agent and by whoever chose "IA principal da conta"; the others
// answer, in order, when an AI fails. The same key can be
// there more than once with other models. Saved all at once.
const props = defineProps({
  settings: { type: Object, required: true },
  // provider_status.providers of the CRM AI settings endpoint, each with its keys.
  providers: { type: Array, required: true },
  // account_ai of the same endpoint: { ready, max, used_by, others }.
  accountAi: { type: Object, required: true },
});
const emit = defineEmits(['updated']);
const { t, locale } = useI18n();

const FIELD_CLASS =
  'w-full !mb-0 px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const rows = ref([]);
const isSaving = ref(false);
const isSwitching = ref(false);
const isConfirmingSwitch = ref(false);
const errorMessage = ref('');

const optionId = (provider, keyId) => `${provider}:${keyId}`;
let lastRow = 0;
const newRow = (choice = '', model = '') => {
  lastRow += 1;
  return { uid: lastRow, choice, model };
};

const savedChain = computed(() => props.settings.ai_chain || []);
const toChain = list =>
  list.map(({ choice, model }) => {
    const [provider, keyId] = choice.split(':');
    return { provider, key_id: Number(keyId), model: model.trim() };
  });
const serialized = chain =>
  JSON.stringify(chain.map(item => [item.provider, item.key_id, item.model]));
const isChanged = computed(
  () => serialized(toChain(rows.value)) !== serialized(savedChain.value)
);

// Only another saved list resets what is being edited.
watch(
  () => serialized(savedChain.value),
  () => {
    rows.value = savedChain.value.map(item =>
      newRow(optionId(item.provider, item.key_id), item.model)
    );
    errorMessage.value = '';
  },
  { immediate: true }
);

// One option for each key, in the shape of a provider of AiProviderModelFields.
const options = computed(() =>
  props.providers.flatMap(provider =>
    (provider.keys || []).map(key => {
      const label = `${providerName(provider.id)} · ${keyLabel(key)}`;
      return {
        id: optionId(provider.id, key.id),
        label:
          key.enabled === false
            ? t('CRM_AI.CHAIN.KEY_OFF', { key: label })
            : label,
        models: provider.models,
        catalog: provider.catalog,
        api_base_url: key.api_base_url,
        key_present: true,
        key,
      };
    })
  )
);
const optionOf = row => options.value.find(item => item.id === row.choice);
// A closed select cuts a long name on a phone: it is repeated whole below it.
const LONG_LABEL = 28;
const longLabel = row => {
  const label = optionOf(row)?.label || '';
  return label.length > LONG_LABEL ? label : '';
};
const refusedText = row => {
  const key = optionOf(row)?.key;
  if (!key?.last_error_code) return '';
  return t('CRM_AI.KEYS.REFUSED', {
    date: formatKeyDate(key.last_error_at, locale.value, true),
    reason: aiErrorLabel(t, key.last_error_code),
  });
};

const positionName = index =>
  index
    ? t('CRM_AI.CHAIN.RESERVE', { position: index })
    : t('CRM_AI.CHAIN.MAIN');
const canAdd = computed(() => rows.value.length < (props.accountAi.max || 10));

const add = () => rows.value.push(newRow());
const remove = index => {
  rows.value.splice(index, 1);
  errorMessage.value = '';
};
const move = (index, step) => {
  const [row] = rows.value.splice(index, 1);
  rows.value.splice(index + step, 0, row);
};

const save = async () => {
  if (isSaving.value) return;
  errorMessage.value = '';
  if (rows.value.some(row => !row.choice || !row.model.trim())) {
    errorMessage.value = t('CRM_AI.CHAIN.INCOMPLETE');
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      ai_chain: toChain(rows.value),
    });
    useAlert(t('CRM_AI.CHAIN.SAVED'));
    emit('updated', data);
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};

// The Equipe de IA and the features without an agent always follow the main AI.
const followers = computed(() =>
  [
    ...(props.accountAi.used_by || []).map(item => item.name),
    t('CRM_AI.AGENTLESS.NAME'),
  ].join(', ')
);
// Without a list and without who chose it, the text of the empty list is enough.
const isStopped = computed(
  () =>
    !props.accountAi.ready &&
    Boolean(props.accountAi.used_by?.length || savedChain.value.length)
);
const others = computed(() =>
  (props.accountAi.others || [])
    .map(item => {
      const ai = [item.provider && providerName(item.provider), item.model]
        .filter(Boolean)
        .join(' · ');
      return ai ? `${item.name} (${ai})` : item.name;
    })
    .join(', ')
);

const switchAll = async () => {
  if (isSwitching.value) return;
  isSwitching.value = true;
  try {
    const { data } = await CrmAiAPI.useAccountAi();
    isConfirmingSwitch.value = false;
    useAlert(t('CRM_AI.CHAIN.SWITCHED'));
    emit('updated', data);
  } catch (error) {
    useAlert(error?.response?.data?.message || t('CRM_AI.SAVE_ERROR'));
  } finally {
    isSwitching.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4 min-w-0"
    data-testid="ai-chain"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.CHAIN.TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.CHAIN.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="isStopped"
      role="alert"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-chain-stopped"
    >
      {{ t('CRM_AI.CHAIN.STOPPED', { names: followers }) }}
    </p>

    <p
      v-if="!options.length && !rows.length"
      class="text-body-main text-n-slate-11 mb-0 break-words"
      data-testid="ai-chain-no-key"
    >
      {{ t('CRM_AI.CHAIN.NO_KEY') }}
    </p>
    <form
      v-else
      class="flex flex-col gap-4 min-w-0"
      data-testid="ai-chain-form"
      novalidate
      @submit.prevent="save"
    >
      <p
        v-if="!rows.length"
        class="text-body-main text-n-slate-11 mb-0 break-words"
        data-testid="ai-chain-empty"
      >
        {{ t('CRM_AI.CHAIN.EMPTY') }}
      </p>
      <ol v-else class="flex flex-col gap-3 m-0 list-none min-w-0">
        <li
          v-for="(row, index) in rows"
          :key="row.uid"
          class="flex flex-col gap-3 rounded-lg bg-n-alpha-1 p-3 min-w-0"
          data-testid="ai-chain-row"
        >
          <div class="flex flex-wrap items-center justify-between gap-2">
            <h4
              class="text-body-main font-medium text-n-slate-12 mb-0 min-w-0 break-words"
            >
              {{ positionName(index) }}
            </h4>
            <div class="flex items-center gap-1">
              <NextButton
                type="button"
                icon="i-lucide-arrow-up"
                :aria-label="`${t('CRM_AI.CHAIN.UP')}: ${positionName(index)}`"
                data-testid="ai-chain-up"
                :disabled="!index"
                slate
                ghost
                sm
                @click="move(index, -1)"
              />
              <NextButton
                type="button"
                icon="i-lucide-arrow-down"
                :aria-label="`${t('CRM_AI.CHAIN.DOWN')}: ${positionName(index)}`"
                data-testid="ai-chain-down"
                :disabled="index === rows.length - 1"
                slate
                ghost
                sm
                @click="move(index, 1)"
              />
              <NextButton
                type="button"
                icon="i-lucide-trash-2"
                :aria-label="`${t('CRM_AI.CHAIN.REMOVE')}: ${positionName(index)}`"
                data-testid="ai-chain-remove"
                ruby
                ghost
                sm
                @click="remove(index)"
              />
            </div>
          </div>
          <AiProviderModelFields
            v-model:provider="row.choice"
            v-model:model="row.model"
            :providers="options"
            :provider-label="t('CRM_AI.CHAIN.KEY')"
            hide-help
            test-prefix="ai-chain"
            :field-class="FIELD_CLASS"
          />
          <p
            v-if="longLabel(row)"
            class="text-label-small text-n-slate-11 mb-0 break-words sm:hidden"
            data-testid="ai-chain-key-name"
          >
            {{ longLabel(row) }}
          </p>
          <p
            v-if="refusedText(row)"
            class="text-label-small text-n-amber-11 mb-0 break-words"
            data-testid="ai-chain-refused"
          >
            {{ refusedText(row) }}
          </p>
        </li>
      </ol>

      <p
        v-if="errorMessage"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-chain-error"
      >
        {{ errorMessage }}
      </p>
      <div class="flex flex-wrap items-center gap-2">
        <NextButton
          v-if="canAdd"
          type="button"
          icon="i-lucide-plus"
          data-testid="ai-chain-add"
          :label="
            rows.length
              ? t('CRM_AI.CHAIN.ADD_RESERVE')
              : t('CRM_AI.CHAIN.ADD_MAIN')
          "
          slate
          faded
          sm
          @click="add"
        />
        <NextButton
          v-if="rows.length || isChanged"
          type="submit"
          data-testid="ai-chain-save"
          :label="t('CRM_AI.CHAIN.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving || !isChanged"
        />
      </div>
    </form>

    <div
      v-if="accountAi.ready"
      class="flex flex-col gap-3 border-t border-n-weak pt-4 min-w-0"
      data-testid="ai-chain-users"
    >
      <p
        class="text-body-main text-n-slate-12 mb-0 break-words"
        data-testid="ai-chain-followers"
      >
        {{ t('CRM_AI.CHAIN.FOLLOWERS', { names: followers }) }}
      </p>
      <template v-if="others">
        <p
          class="text-body-main text-n-slate-11 mb-0 break-words"
          data-testid="ai-chain-others"
        >
          {{ t('CRM_AI.CHAIN.OTHERS', { names: others }) }}
        </p>
        <div
          v-if="isConfirmingSwitch"
          class="flex flex-col gap-2 rounded-xl bg-n-alpha-1 px-3 py-2"
          data-testid="ai-chain-confirm-switch"
        >
          <p class="text-body-main text-n-slate-12 mb-0 break-words">
            {{ t('CRM_AI.CHAIN.CONFIRM_SWITCH') }}
          </p>
          <div class="flex flex-wrap gap-2">
            <NextButton
              type="button"
              data-testid="ai-chain-switch-yes"
              :label="t('CRM_AI.CHAIN.CONFIRM_SWITCH_YES')"
              sm
              :is-loading="isSwitching"
              :disabled="isSwitching"
              @click="switchAll"
            />
            <NextButton
              type="button"
              data-testid="ai-chain-switch-no"
              :label="t('CRM_AI.PROVIDER.CANCEL')"
              slate
              faded
              sm
              @click="isConfirmingSwitch = false"
            />
          </div>
        </div>
        <div v-else>
          <NextButton
            type="button"
            data-testid="ai-chain-switch"
            :label="t('CRM_AI.CHAIN.SWITCH')"
            slate
            faded
            sm
            :disabled="isChanged"
            @click="isConfirmingSwitch = true"
          />
        </div>
      </template>
    </div>
  </section>
</template>
