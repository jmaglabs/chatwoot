<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiTeamAgentDialog from './AiTeamAgentDialog.vue';
import {
  ANALYZE_TAB_QUERY,
  CURATOR_SETUP_QUERY,
  apiError,
  curatorTabOf,
} from '../helpers';

// The AI of the Cérebro, on top of its page: the Curador (learns from the
// conversations) and the Treinador (what customers repeat). Its switch saves at
// once; "Configurar" opens its dialog (when and how much it reads, ask or save
// alone, instructions, "Analisar um período"). ?configurar=curator opens it
// from a link and &parte= in one of its tabs. Only administrators change it;
// the roles with ai_agent_manage see how it is set.
// changed: what the page shows of it may be old (switch, a reading, saving).
const emit = defineEmits(['changed']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const agents = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const isSaving = ref(false);

const curator = computed(() =>
  agents.value.find(agent => agent.kind === 'curator' && agent.available)
);
// The Auditor reads together with the Curador: the dialog tells it apart.
const auditor = computed(
  () =>
    agents.value.find(
      agent => agent.merged_into === 'curator' && agent.own_switch !== false
    ) || null
);
const allowed = computed(() => Boolean(curator.value?.allowed));
const learning = computed(() => curator.value?.learning || null);

const schedule = computed(() => {
  if (!learning.value) return '';
  if (learning.value.schedule === 'on_demand') {
    return t('CRM_AI_TEAM.CURATOR.SUMMARY_ON_DEMAND');
  }
  if (learning.value.schedule === 'resolve') {
    return t('CRM_AI_TEAM.CURATOR.SUMMARY_RESOLVE');
  }
  const limit = learning.value.daily_limit;
  return limit == null
    ? t('CRM_AI_TEAM.CURATOR.SUMMARY_DAILY_ALL')
    : t('CRM_AI_TEAM.CURATOR.SUMMARY_DAILY', { count: limit }, limit);
});
const saveMode = computed(() =>
  curator.value?.autonomy === 'auto'
    ? t('CRM_AI_TEAM.CURATOR.SUMMARY_SAVES_ALONE')
    : t('CRM_AI_TEAM.BRAIN.ASKS_APPROVAL')
);

// quiet: read again without the spinner (after the dialog).
const load = async ({ quiet = false } = {}) => {
  if (!quiet) isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await AiTeamAgentsAPI.get();
    agents.value = data.payload || [];
  } catch (error) {
    if (!quiet) hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const replace = agent => {
  agents.value = agents.value.map(item =>
    item.kind === agent.kind ? agent : item
  );
};

const toggle = async () => {
  isSaving.value = true;
  try {
    const { data } = await AiTeamAgentsAPI.update('curator', {
      enabled: !curator.value.enabled,
    });
    replace(data);
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
    emit('changed');
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

const dialog = ref(null);
const isOpen = ref(false);
const openDialog = async tab => {
  await nextTick();
  isOpen.value = true;
  dialog.value?.open(tab);
};
const configuring = computed(
  () => route.query?.configurar === CURATOR_SETUP_QUERY
);
// An administrator opens it through the address, so it can be shared and Back
// closes it; the others open it just to read.
const open = parte => {
  if (!allowed.value) openDialog();
  else if (!configuring.value) {
    router.push({
      query: { ...route.query, configurar: CURATOR_SETUP_QUERY, parte },
    });
  }
};
watch(
  () => configuring.value && allowed.value,
  asked => {
    if (asked) openDialog(curatorTabOf(route.query));
    else if (isOpen.value) dialog.value?.close();
  },
  { immediate: true }
);
watch(
  () => route.query?.parte,
  parte => {
    if (parte && configuring.value && isOpen.value) {
      dialog.value?.showTab(curatorTabOf(route.query));
    }
  }
);

const onClosed = () => {
  isOpen.value = false;
  if (configuring.value) {
    router.replace({
      query: { ...route.query, configurar: undefined, parte: undefined },
    });
  }
  load({ quiet: true });
  emit('changed');
};

onMounted(load);
</script>

<template>
  <div v-if="isLoading" class="flex justify-center py-4"><Spinner /></div>
  <div
    v-else-if="hasError"
    class="flex flex-wrap items-center gap-3"
    data-testid="brain-setup-error"
  >
    <p class="m-0 text-sm break-words text-n-ruby-11">
      {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
    </p>
    <Button
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      :label="t('CRM_AI_TEAM.RETRY')"
      data-testid="brain-setup-retry"
      @click="load()"
    />
  </div>
  <section
    v-else-if="curator"
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
    data-testid="brain-setup"
  >
    <div class="flex items-start justify-between min-w-0 gap-3">
      <div class="flex flex-col min-w-0 gap-1">
        <h2 class="flex gap-2 m-0 text-sm font-medium text-n-slate-12">
          <span
            class="mt-0.5 i-lucide-bot size-4 shrink-0 text-n-iris-11"
            aria-hidden="true"
          />
          <span class="min-w-0 break-words">
            {{ t('CRM_AI_TEAM.BRAIN.TITLE') }}
          </span>
        </h2>
        <p class="m-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_TEAM.BRAIN.DESCRIPTION') }}
        </p>
      </div>
      <Switch
        :model-value="curator.enabled"
        :disabled="isSaving || !allowed"
        :aria-label="t('CRM_AI_TEAM.CURATOR.LEARN_SWITCH')"
        class="mt-0.5 shrink-0"
        data-testid="brain-setup-switch"
        @update:model-value="toggle"
      />
    </div>
    <ul
      class="flex flex-wrap min-w-0 gap-2 p-0 m-0 list-none"
      data-testid="brain-setup-summary"
    >
      <li
        class="px-2 py-0.5 text-xs break-words rounded-md"
        :class="
          curator.enabled
            ? 'bg-n-teal-2 text-n-teal-11'
            : 'bg-n-alpha-2 text-n-slate-11'
        "
      >
        {{
          curator.enabled
            ? t('CRM_AI_TEAM.BRAIN.LEARNING_ON')
            : t('CRM_AI_TEAM.BRAIN.LEARNING_OFF')
        }}
      </li>
      <li
        v-if="schedule"
        class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-12"
      >
        {{ schedule }}
      </li>
      <li
        class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-12"
      >
        {{ saveMode }}
      </li>
    </ul>
    <div class="flex flex-wrap min-w-0 gap-2">
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        class="max-w-full"
        icon="i-lucide-sliders-horizontal"
        data-testid="brain-setup-open"
        :label="
          allowed
            ? t('CRM_AI_TEAM.BRAIN.CONFIGURE')
            : t('CRM_AI_TEAM.SETTINGS.DETAILS')
        "
        @click="open()"
      />
      <Button
        v-if="allowed"
        type="button"
        size="sm"
        variant="faded"
        class="max-w-full"
        icon="i-lucide-book-open-check"
        data-testid="ai-team-curator-analyze-open"
        :label="t('CRM_AI_TEAM.CURATOR.ANALYZE')"
        @click="open(ANALYZE_TAB_QUERY)"
      />
    </div>
  </section>
  <AiTeamAgentDialog
    ref="dialog"
    :agent="curator"
    :partner="auditor"
    @saved="replace"
    @close="onClosed"
  />
</template>
